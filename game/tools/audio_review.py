#!/usr/bin/env python3
"""Listening material for a reviewer who cannot listen: demonstration mixes,
measurements and plots of the game's sound, written to one folder per round.

  python game/tools/audio_review.py <out dir> [--fight a.wav] [--score b.wav --curve c.json] [--only weapons|score]

Writes, from the files in game/assets/audio:
  weapons_near.wav     every weapon, three close takes each (the time of each
                       one is in index.md)
  weapons_far.wav      the same weapons heard from far off
  impacts.wav          bullet impacts, shell and rocket bursts, vehicle and
                       building explosions, collapse
  metrics.md           one row per take and per key: loudness, peak, crest,
                       decay, centroid, band shares, "boxiness" and
                       "drum-likeness" measures, how alike the takes are
  *.png                spectrogram and level sheets for each family
and, given recordings of the game itself (see audio_demo.gd and music_demo.gd),
level-over-time plots and spectrograms of the firefight and of the score.
"""
import json
import os
import sys

import numpy as np
import scipy.signal as sg
import soundfile as sf

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import audio_report as rep  # noqa: E402

AUDIO = os.path.normpath(os.path.join(HERE, "..", "assets", "audio"))
SR = 48000

WEAPONS = [("rifle", "rifle (assault rifle, squad)"), ("sniper", "long rifle (sniper)"), ("mg", "machine gun (infantry)"),
           ("bunker", "bunker gun (heavy MG in a bunker)"), ("autocannon", "autocannon (IFV)"), ("launcher", "launcher (shoulder AT rocket)"),
           ("rocket", "rocket salvo (rocket truck)"), ("atgun", "anti-tank gun (towed)"), ("cannon", "tank cannon")]
IMPACTS = [("hit_dirt", "bullet into earth"), ("hit_wall", "bullet into concrete"), ("hit_metal", "bullet on armour"),
           ("boom_small", "shell burst (tank/AT/autocannon round landing)"), ("boom", "rocket burst"),
           ("boom_veh", "vehicle destroyed"), ("boom_big", "building destroyed"), ("collapse", "building section collapsing"),
           ("hit_shell", "autocannon round bursting where it lands"), ("clang", "turret or plate landing on a wreck")]


def load(path):
    x, sr = rep.load(path)
    if x.ndim == 1:
        x = np.stack([x, x], axis=1)
    if sr != SR:
        x = sg.resample_poly(x, SR, sr, axis=0)
    return x


def takes(key, tier):
    out = []
    for v in range(1, 12):
        for ext in (".wav", ".ogg"):
            p = os.path.join(AUDIO, "%s_%s%d%s" % (key, tier, v, ext))
            if os.path.exists(p):
                out.append(("%s_%s%d" % (key, tier, v), p))
                break
    return out


def db(x):
    return 20.0 * np.log10(np.maximum(x, 1e-9))


def lufs_integrated(x, sr=SR):
    """BS.1770-4 integrated loudness with the absolute and relative gates."""
    kw = rep.k_weight(x, sr)
    p = np.sum(kw ** 2, axis=1) if kw.ndim == 2 else kw ** 2
    blk, hop = int(0.4 * sr), int(0.1 * sr)
    if len(p) < blk:
        return -0.691 + 10 * np.log10(np.mean(p) + 1e-12)
    cs = np.concatenate([[0.0], np.cumsum(p)])
    z = (cs[blk::hop][:max(1, (len(p) - blk) // hop + 1)] - cs[:-blk:hop][:max(1, (len(p) - blk) // hop + 1)]) / blk
    l = -0.691 + 10 * np.log10(z + 1e-12)
    z = z[l > -70]
    if len(z) == 0:
        return -70.0
    rel = -0.691 + 10 * np.log10(np.mean(z)) - 10
    z2 = z[(-0.691 + 10 * np.log10(z + 1e-12)) > rel]
    return -0.691 + 10 * np.log10(np.mean(z2 if len(z2) else z))


def short_term(x, sr=SR, win=3.0, hop=0.25):
    """Short-term loudness (3 s window) and momentary (0.4 s) over time."""
    kw = rep.k_weight(x, sr)
    p = np.sum(kw ** 2, axis=1)
    cs = np.concatenate([[0.0], np.cumsum(p)])
    out = []
    for w in (win, 0.4):
        n = int(w * sr)
        idx = np.arange(0, max(1, len(p) - n), int(hop * sr))
        out.append((idx / sr + w / 2, -0.691 + 10 * np.log10((cs[idx + n] - cs[idx]) / n + 1e-12)))
    return out


def band_env(mono, lo, hi, sr=SR, ms=5.0):
    y = sg.sosfiltfilt(sg.butter(3, [lo, hi], "band", fs=sr, output="sos"), mono)
    n = max(1, int(ms / 1000 * sr))
    e = np.sqrt(np.convolve(y ** 2, np.ones(n) / n, "same"))
    return e


def one_shot(x, sr=SR):
    """Measures one take."""
    mono = x.mean(axis=1)
    m = rep.measure(x, sr)
    a = np.abs(mono)
    ipk = int(np.argmax(a))
    i0 = int(np.nonzero(a > a[ipk] * 0.05)[0][0])
    e = mono[i0:] ** 2
    tot = np.sum(e) + 1e-20
    # Direct share: energy in the first 8 ms after the onset; tail share after 80 ms.
    d8 = np.sum(e[:int(0.008 * sr)]) / tot
    t80 = np.sum(e[int(0.08 * sr):]) / tot
    # Boxiness: the share of energy between 250 and 900 Hz in the first 150 ms,
    # where a small resonant body (a drum shell, a can) puts it.
    seg = mono[i0:i0 + int(0.15 * sr)]
    sp = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), 1 << 15)) ** 2
    f = np.fft.rfftfreq(1 << 15, 1.0 / sr)
    box = 100 * np.sum(sp[(f >= 250) & (f < 900)]) / (np.sum(sp[f >= 40]) + 1e-20)
    # Resonance: the highest narrow peak (dB above a third-octave smoothing)
    # between 80 Hz and 4 kHz in the whole take: a ring, a mode, a comb.
    # Welch-averaged, so the random peaks of noise average out and what is
    # left is a real resonance.
    body = mono[i0:]
    nps = min(4096, len(body))
    fw, spw = sg.welch(body, sr, nperseg=nps, noverlap=nps * 3 // 4, nfft=1 << 14)
    fine = 10 * np.log10(spw + 1e-20)
    lf = np.log(np.maximum(fw, 1.0))
    order = np.argsort(lf)
    # Third-octave moving average on a log axis.
    grid = np.linspace(np.log(60), np.log(6000), 600)
    gv = np.interp(grid, lf[order], fine[order])
    k = int(round(600 / (np.log(6000 / 60) / np.log(2 ** (1 / 3)))))
    gsm = np.convolve(gv, np.ones(k) / k, "same")
    band = (grid > np.log(80)) & (grid < np.log(4000))
    res = float(np.max((gv - gsm)[band]))
    # Drum-likeness: in the low band (60-250 Hz), how cleanly the level falls
    # from 15 ms to 400 ms after the onset (20 ms windows). A struck skin
    # dies in a straight line in dB (residual near 1 dB); band noise has
    # about 4-5 dB of grain whatever it is; rolling outdoor rumble wanders more.
    env = db(band_env(mono, 60, 250, sr, 20.0))[i0:]
    t = np.arange(len(env)) / sr
    sel = (t > 0.015) & (t < 0.4) & (env > env.max() - 45)
    if np.sum(sel) > 50:
        c = np.polyfit(t[sel], env[sel], 1)
        smooth_res = float(np.std(env[sel] - np.polyval(c, t[sel])))
        low_slope = float(c[0])
    else:
        smooth_res, low_slope = float("nan"), float("nan")
    # Low-band ring time: from the low band's peak to 20 dB below it.
    lp_env = env
    ip = int(np.argmax(lp_env[:int(0.2 * sr)]))
    below = np.nonzero(lp_env[ip:] < lp_env[ip] - 20)[0]
    low20 = below[0] / sr * 1000 if len(below) else float("nan")
    # Discrete echoes: the highest peak of the envelope autocorrelation
    # between 40 and 600 ms (a repeat of the shot).
    envw = band_env(mono, 300, 6000, sr, 3.0)[i0:]
    envw = envw - np.convolve(envw, np.ones(int(0.05 * sr)) / int(0.05 * sr), "same")
    ac = sg.fftconvolve(envw, envw[::-1])[len(envw) - 1:]
    ac /= ac[0] + 1e-20
    lo_, hi_ = int(0.04 * sr), min(len(ac), int(0.6 * sr))
    echo = float(np.max(ac[lo_:hi_])) if hi_ > lo_ else 0.0
    m.update({"d8": 100 * d8, "t80": 100 * t80, "box": box, "res": res, "smooth": smooth_res, "lowslope": low_slope, "low20": low20, "echo": echo})
    return m


def similarity(a, b, sr=SR):
    """Peak normalised cross-correlation of the first 250 ms: 1 = the same take."""
    n = int(0.25 * sr)
    a = a.mean(axis=1)[:n]
    b = b.mean(axis=1)[:n]
    c = sg.fftconvolve(a, b[::-1])
    return float(np.max(np.abs(c)) / (np.sqrt(np.sum(a ** 2) * np.sum(b ** 2)) + 1e-12))


def spec_db(mono, sr=SR, nfft=2048, hop=256):
    f, t, s = sg.spectrogram(mono, sr, nperseg=nfft, noverlap=nfft - hop, window="hann", mode="psd")
    return f, t, 10 * np.log10(s + 1e-14)


def plot_family(path, title, items, span):
    """items: [(label, x)]: one column per take, waveform level in dB above
    a log-frequency spectrogram, all on the same time axis."""
    n = len(items)
    fig, axes = plt.subplots(2, n, figsize=(3.2 * n + 1, 6.0), gridspec_kw={"height_ratios": [1, 2.2]}, squeeze=False)
    for k, (label, x) in enumerate(items):
        mono = x.mean(axis=1)
        mono = np.concatenate([np.zeros(int(0.01 * SR)), mono])
        mono = np.concatenate([mono, np.zeros(max(0, int(span * SR) - len(mono)))])[:int(span * SR)]
        t = np.arange(len(mono)) / SR
        ax = axes[0][k]
        env = db(np.sqrt(np.convolve(mono ** 2, np.ones(240) / 240, "same")))
        lowe = db(band_env(mono, 60, 250))
        ax.plot(t, env, lw=0.7, color="#1f77b4", label="broadband")
        ax.plot(t, lowe, lw=0.7, color="#d62728", label="60-250 Hz")
        ax.set_ylim(-80, 0)
        ax.set_xlim(0, span)
        ax.set_title(label, fontsize=9)
        ax.grid(alpha=0.3)
        if k == 0:
            ax.set_ylabel("level dBFS (5 ms RMS)")
            ax.legend(fontsize=7, loc="upper right")
        ax = axes[1][k]
        f, tt, s = spec_db(mono)
        s -= s.max()
        ax.pcolormesh(tt, f, s, vmin=-90, vmax=0, cmap="magma", shading="auto")
        ax.set_yscale("log")
        ax.set_ylim(40, 20000)
        ax.set_xlim(0, span)
        ax.set_xlabel("s")
        if k == 0:
            ax.set_ylabel("Hz")
    fig.suptitle(title, fontsize=11)
    fig.tight_layout()
    fig.savefig(path, dpi=80)
    plt.close(fig)


def plot_long(path, title, x, curve=None, marks=()):
    """A long recording: spectrogram, short-term and momentary loudness, and
    (for the score) the intensity curve and layer gains the director used."""
    mono = x.mean(axis=1)
    rows = 3 if curve is not None else 2
    fig, axes = plt.subplots(rows, 1, figsize=(16, 3.0 * rows + 1), sharex=True)
    f, t, s = spec_db(mono, nfft=4096, hop=2048)
    s -= s.max()
    axes[0].pcolormesh(t, f, s, vmin=-90, vmax=0, cmap="magma", shading="auto")
    axes[0].set_yscale("log")
    axes[0].set_ylim(30, 20000)
    axes[0].set_ylabel("Hz")
    (st, sl), (mt, ml) = short_term(x)
    axes[1].plot(mt, ml, lw=0.5, color="#999999", label="momentary (0.4 s)")
    axes[1].plot(st, sl, lw=1.5, color="#1f77b4", label="short-term (3 s)")
    axes[1].set_ylim(-50, 0)
    axes[1].set_ylabel("LUFS")
    axes[1].grid(alpha=0.3)
    axes[1].legend(fontsize=8, loc="upper left")
    for at, label in marks:
        for ax in axes:
            ax.axvline(at, color="#2ca02c", lw=0.8, alpha=0.7)
        axes[1].text(at, -3, label, fontsize=7, rotation=90, va="top")
    if curve is not None:
        ax = axes[2]
        ct = np.array(curve["t"])
        ax.plot(ct, curve["intensity"], lw=2.0, color="k", label="intensity")
        if "target" in curve:
            ax.plot(ct, curve["target"], lw=0.8, color="#888888", label="raw target")
        for name, g in curve.get("layers", {}).items():
            ax.plot(ct, g, lw=1.0, label=name)
        ax.set_ylim(-0.05, 1.05)
        ax.set_ylabel("0..1")
        ax.grid(alpha=0.3)
        ax.legend(fontsize=8, loc="upper left", ncol=4)
    axes[-1].set_xlabel("s")
    fig.suptitle(title)
    fig.tight_layout()
    fig.savefig(path, dpi=70)
    plt.close(fig)


def sequence(groups, gap=0.35, tail=0.6):
    """Lays takes end to end. groups: [(title, [(label, x)])]. Returns the mix
    and an index of where everything starts."""
    parts, index, at = [], [], 0.0
    for title, items in groups:
        index.append((at, "== " + title))
        for label, x in items:
            parts.append((x, at))
            index.append((at, label))
            at += len(x) / SR + gap
        at += tail
    out = np.zeros((int((at + 0.5) * SR), 2))
    for x, a in parts:
        i = int(a * SR)
        out[i:i + len(x)] += x
    return out, index


def table(rows, head):
    out = ["| " + " | ".join(head) + " |", "|" + "---|" * len(head)]
    out += ["| " + " | ".join(r) + " |" for r in rows]
    return "\n".join(out)


def weapons(out):
    lines = ["# Measurements", "",
             "Per take. L400: loudest 400 ms (K-weighted, ~LUFS). crest: peak over RMS. T60: Schroeder decay of the whole take. "
             "d8: % of energy in the first 8 ms after the onset (direct sound). t80: % of energy later than 80 ms (tail). "
             "box: % of energy in 250-900 Hz during the first 150 ms. res: highest narrow spectral peak above a third-octave "
             "smoothing, 80 Hz-4 kHz, dB (rings, modes, combs). smooth: std (dB) of the 60-250 Hz level around a straight-line "
             "fit from 15 to 400 ms (near 0 = a clean exponential decay, like a struck drum; real outdoor rumble wanders). "
             "low20: ms for the 60-250 Hz band to fall 20 dB from its peak. echo: peak of the envelope autocorrelation "
             "between 40 and 600 ms (1 = an exact repeat). cent: spectral centroid Hz. Bands: % energy sub<80, bass 80-250, "
             "low-mid 250-1k, presence 1-4k, air 4-12k.", ""]
    head = ["take", "len s", "peak", "L400", "crest", "T60", "d8%", "t80%", "box%", "res dB", "smooth dB", "low20 ms", "echo", "cent", "sub/bas/lmd/prs/air"]
    keyrows = []
    groups_n, groups_f, groups_i = [], [], []
    for key, desc in WEAPONS + IMPACTS:
        rows = []
        for tier in ("n", "f"):
            tk = takes(key, tier)
            if not tk:
                continue
            xs = [(name, load(p)) for name, p in tk]
            ms = []
            for name, x in xs:
                m = one_shot(x)
                ms.append(m)
                rows.append([name, "%.2f" % m["dur"], "%.1f" % m["peak"], "%.1f" % m["lmax"], "%.1f" % m["crest"], "%.2f" % m["t60"],
                             "%.0f" % m["d8"], "%.0f" % m["t80"], "%.0f" % m["box"], "%.1f" % m["res"], "%.2f" % m["smooth"],
                             "%.0f" % m["low20"], "%.2f" % m["echo"], "%.0f" % m["cent"], "/".join("%.0f" % b for b in m["bands"])])
            sims = [similarity(xs[a][1], xs[b][1]) for a in range(len(xs)) for b in range(a + 1, len(xs))]
            avg = lambda k: float(np.nanmean([m[k] for m in ms]))
            keyrows.append(["%s_%s" % (key, tier), desc, str(len(xs)), "%.1f" % avg("lmax"), "%.1f" % avg("crest"), "%.2f" % avg("t60"),
                            "%.0f" % avg("d8"), "%.0f" % avg("t80"), "%.0f" % avg("box"), "%.1f" % avg("res"), "%.2f" % avg("smooth"),
                            "%.0f" % avg("low20"), "%.2f" % avg("echo"), "%.0f" % avg("cent"), ("%.2f" % max(sims)) if sims else "-"])
            span = min(3.5, max(len(x) for _, x in xs) / SR + 0.05)
            plot_family(os.path.join(out, "%s_%s.png" % (key, tier)), "%s, %s (%s)" % (key, "close" if tier == "n" else "far", desc), xs[:4], span)
            pick = xs[:3] if tier == "n" else xs[:2]
            if (key, desc) in WEAPONS:
                (groups_n if tier == "n" else groups_f).append(("%s: %s" % (key, desc), pick))
            else:
                groups_i.append(("%s (%s): %s" % (key, "close" if tier == "n" else "far", desc), pick))
        lines += ["## " + key, "", table(rows, head), ""]
    summary = ["# Per key (means over takes)", "", "max sim: the most alike pair of takes (1 = identical).", "",
               table(keyrows, ["key", "what", "n", "L400", "crest", "T60", "d8%", "t80%", "box%", "res dB", "smooth dB", "low20 ms", "echo", "cent", "max sim"]), ""]
    open(os.path.join(out, "metrics.md"), "w", encoding="utf-8").write("\n".join(summary + lines) + "\n")
    idx_lines = ["# Where things are in the demonstration files", ""]
    for name, groups in (("weapons_near.wav", groups_n), ("weapons_far.wav", groups_f), ("impacts.wav", groups_i)):
        mix, index = sequence(groups)
        mix *= 0.89 / (np.max(np.abs(mix)) + 1e-9)
        sf.write(os.path.join(out, name), mix, SR, subtype="PCM_16")
        idx_lines += ["## " + name, ""] + ["- %6.2f s  %s" % (a, l) for a, l in index] + [""]
    open(os.path.join(out, "index.md"), "a", encoding="utf-8").write("\n".join(idx_lines) + "\n")
    print("\n".join(summary))


def recording(out, path, name, title, curve_path=None):
    x = load(path) if not path.endswith(".avi") else None
    if x is None:
        import subprocess
        import tempfile
        tmp = os.path.join(tempfile.gettempdir(), "audio_review_tmp.wav")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", path, "-vn", "-c:a", "pcm_s16le", tmp], check=True)
        x = load(tmp)
        os.remove(tmp)
    sf.write(os.path.join(out, name + ".wav"), x, SR, subtype="PCM_16")
    curve, marks = None, []
    if curve_path and os.path.exists(curve_path):
        curve = json.load(open(curve_path))
        marks = [(float(a), str(b)) for a, b in curve.get("marks", [])]
    plot_long(os.path.join(out, name + ".png"), title, x, curve, marks)
    (st, sl), (mt, ml) = short_term(x)
    m = rep.measure(x, SR)
    tp = db(np.max(np.abs(sg.resample_poly(x, 4, 1, axis=0))))
    txt = ["## %s" % name, "", "%s: %.1f s, sample peak %.1f dBFS, true peak (4x) %.1f dBTP, integrated %.1f LUFS, loudness range (10th-95th pct of short-term) %.1f LU, "
           "crest %.1f dB" % (title, m["dur"], m["peak"], tp, lufs_integrated(x), np.percentile(sl, 95) - np.percentile(sl, 10), m["crest"]),
           "", "Bands: sub %.0f%%, bass %.0f%%, low-mid %.0f%%, presence %.0f%%, air %.0f%%." % tuple(m["bands"]), "",
           "Short-term loudness every 5 s (LUFS): " + ", ".join("%d s %.1f" % (int(t), l) for t, l in zip(st, sl) if abs(t / 5 - round(t / 5)) < 0.03), ""]
    open(os.path.join(out, "metrics_long.md"), "a", encoding="utf-8").write("\n".join(txt) + "\n")
    print("\n".join(txt))


STEMS = ["mus_bed", "mus_pulse", "mus_drive", "mus_high", "mus_rise", "mus_clock"]
STINGS = ["stg_wave", "stg_attack", "stg_objective", "stg_victory", "stg_defeat"]


def music(out):
    """The score's stems and stingers as WAVs, their measurements, and the
    loudness of each build-up stage (bed alone, + pulse, + drive, + high,
    + rise) at full level."""
    mdir = os.path.join(out, "music")
    os.makedirs(mdir, exist_ok=True)
    xs = {}
    rows = []
    for n in STEMS:
        x = load(os.path.join(AUDIO, n + ".ogg"))
        xs[n] = x
        sf.write(os.path.join(mdir, n + ".wav"), x, SR, subtype="PCM_16")
        m = rep.measure(x, SR)
        mono = x.mean(axis=1)
        d = np.abs(np.diff(mono))
        rows.append([n, "%.2f" % (len(x) / SR), "%.1f" % lufs_integrated(x), "%.1f" % m["peak"], "%.1f" % m["crest"], "%.0f" % m["cent"],
                     "/".join("%.0f" % b for b in m["bands"]), "%.0f" % m["phone"], "%.4f / %.4f" % (abs(mono[0] - mono[-1]), np.percentile(d, 99.9))])
    fig, axes = plt.subplots(len(STEMS), 1, figsize=(16, 2.4 * len(STEMS)), sharex=True)
    for k, n in enumerate(STEMS):
        f, t, s = spec_db(xs[n].mean(axis=1), nfft=4096, hop=1024)
        s -= s.max()
        axes[k].pcolormesh(t, f, s, vmin=-80, vmax=0, cmap="magma", shading="auto")
        axes[k].set_yscale("log")
        axes[k].set_ylim(30, 16000)
        axes[k].set_ylabel(n)
        for b in range(0, 33, 4):
            axes[k].axvline(b * 2.0, color="w", lw=0.4, alpha=0.4)
    axes[-1].set_xlabel("s (white lines every 4 bars)")
    fig.suptitle("Score stems, one 64 s loop each (32 bars at 120 bpm)")
    fig.tight_layout()
    fig.savefig(os.path.join(out, "stems.png"), dpi=60)
    plt.close(fig)
    stage = []
    acc = None
    for n in STEMS:
        acc = xs[n] if acc is None else acc + xs[n]
        stage.append(["+ " + n if len(stage) else n, "%.1f" % lufs_integrated(acc), "%.1f" % db(np.max(np.abs(acc)))])
    srows = []
    sitems = []
    for n in STINGS:
        p = os.path.join(AUDIO, n + ".ogg")
        if not os.path.exists(p):
            continue
        x = load(p)
        sf.write(os.path.join(mdir, n + ".wav"), x, SR, subtype="PCM_16")
        m = rep.measure(x, SR)
        srows.append([n, "%.2f" % m["dur"], "%.1f" % m["lmax"], "%.1f" % m["peak"], "%.0f" % m["cent"], "/".join("%.0f" % b for b in m["bands"])])
        sitems.append((n, x))
    if sitems:
        plot_family(os.path.join(out, "stingers.png"), "Stingers", sitems, max(len(x) for _, x in sitems) / SR)
    sfx_src = open(os.path.join(HERE, "..", "view", "sfx.gd"), encoding="utf-8").read()
    score_db = sfx_src.split("const SCORE_DB := ")[1].splitlines()[0] if "const SCORE_DB := " in sfx_src else "?"
    txt = ["# Score measurements", "",
           "Stems (at the levels they are stored; the game sets each one's gain 0..1, then %s dB for the whole score, sfx.gd SCORE_DB):" % score_db, "",
           table(rows, ["stem", "len s", "LUFS", "peak", "crest", "cent Hz", "sub/bas/lmd/prs/air %", "150 Hz-4 kHz %", "loop seam step / 99.9th pct step"]), "",
           "Build-up stages with every stem at full gain (what each new layer adds):", "",
           table(stage, ["layers", "LUFS", "peak dBFS"]), "",
           "Stingers (one-shots; the game starts each so its hit lands on a beat):", "",
           table(srows, ["stinger", "len s", "L400", "peak", "cent Hz", "sub/bas/lmd/prs/air %"]), ""]
    open(os.path.join(out, "metrics_music.md"), "w", encoding="utf-8").write("\n".join(txt) + "\n")
    print("\n".join(txt))


def main():
    args = sys.argv[1:]
    out = args[0]
    os.makedirs(out, exist_ok=True)
    opt = {}
    k = 1
    while k < len(args):
        if args[k].startswith("--") and k + 1 < len(args):
            opt[args[k][2:]] = args[k + 1]
            k += 2
        else:
            k += 1
    # Only what this pass writes is started afresh (the weapons pass and the
    # music pass write to the same folder).
    fresh = []
    if opt.get("only", "weapons") == "weapons" or "only" not in opt:
        fresh.append("index.md")
    if "fight" in opt or "battle" in opt:
        # The weapons pass starts it; the music pass that follows appends.
        fresh.append("metrics_long.md")
    for f in fresh:
        if os.path.exists(os.path.join(out, f)):
            os.remove(os.path.join(out, f))
    if opt.get("only", "weapons") == "weapons" or "only" not in opt:
        weapons(out)
    if opt.get("only") == "music":
        music(out)
    if "fight" in opt:
        recording(out, opt["fight"], "firefight", "Firefight recorded from the game's own mixer (audio_demo.gd fight)")
    if "battle" in opt:
        recording(out, opt["battle"], "battle", "A real staged fight beside the player's base (game -- --play --fight), music and all")
    if "score" in opt:
        recording(out, opt["score"], "score_timeline", "Adaptive score, music only, recorded from the game (music_demo.gd --no-sfx)", opt.get("curve"))
    if "scoremix" in opt:
        recording(out, opt["scoremix"], "score_with_battle", "Adaptive score under battle sound, recorded from the game (music_demo.gd)", opt.get("curvemix"))


if __name__ == "__main__":
    main()
