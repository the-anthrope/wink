#!/usr/bin/env python3
"""Measures the game's real output mix from a recorded run.

Record a fight with sound into a movie (no speakers needed):
  godot --path game --resolution 640x360 --write-movie out/fight.avi --fixed-fps 30 -- --play --fight --sfxlog --out=<folder>
then:
  python game/tools/audio_mix.py out/fight.avi [out/mix.png]

Prints, second by second, the peak and loudness of what a player would hear,
how often the output touches full scale, the stereo balance and the band
energies; and saves a spectrogram of the whole run.
"""
import os
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import audio_report as rep


def main():
    src = sys.argv[1]
    wav = os.path.join(tempfile.gettempdir(), "audio_mix_tmp.wav")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", src, "-vn", "-c:a", "pcm_s16le", wav], check=True)
    x, sr = sf.read(wav)
    os.remove(wav)
    if x.ndim == 1:
        x = x[:, None].repeat(2, axis=1)
    m = rep.measure(x, sr)
    print("whole run: %.1f s at %d Hz, peak %.1f dBFS, loudness %.1f LUFS, crest %.1f dB" % (m["dur"], sr, m["peak"], m["lufs"], m["crest"]))
    print("bands: sub %.0f%%  bass %.0f%%  low-mid %.0f%%  presence %.0f%%  air %.0f%%   phone band (150 Hz-4 kHz) %.0f%%" % (*m["bands"], m["phone"]))
    full = np.sum(np.abs(x) >= 0.999)
    print("samples at full scale: %d (%.4f%%)" % (full, 100.0 * full / x.size))
    l, r = x[:, 0], x[:, 1]
    corr = float(np.sum(l * r) / (np.sqrt(np.sum(l * l) * np.sum(r * r)) + 1e-12))
    print("left/right: L %.1f dB, R %.1f dB, correlation %.2f (1 = mono, 0 = fully wide)" % (
        10 * np.log10(np.mean(l * l) + 1e-12), 10 * np.log10(np.mean(r * r) + 1e-12), corr))
    print()
    print("sec   peak   LUFS   phone%")
    kw = rep.k_weight(x, sr)
    for s in range(int(m["dur"])):
        seg = x[s * sr:(s + 1) * sr]
        k = kw[s * sr:(s + 1) * sr]
        pk = 20 * np.log10(np.max(np.abs(seg)) + 1e-9)
        lu = -0.691 + 10 * np.log10(np.sum(np.mean(k ** 2, axis=0)) + 1e-12)
        sp = np.abs(np.fft.rfft(seg.mean(axis=1))) ** 2
        f = np.fft.rfftfreq(len(seg), 1.0 / sr)
        ph = 100.0 * np.sum(sp[(f >= 150) & (f < 4000)]) / (np.sum(sp[f >= 20]) + 1e-20)
        print("%3d  %6.1f %6.1f   %3.0f   %s" % (s, pk, lu, ph, "#" * max(0, int((lu + 50) / 1.5))))
    if len(sys.argv) > 2:
        rep.spectrogram(x, sr, 1200, 300, m["dur"]).save(sys.argv[2])
        print("spectrogram:", sys.argv[2])


if __name__ == "__main__":
    main()
