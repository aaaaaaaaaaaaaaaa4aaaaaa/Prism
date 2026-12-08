#!/usr/bin/env python3
"""Synthesise Prism's seamless menu loop (game/audio/menu_loop.ogg).

Mellow synthwave at 112 BPM: Fmaj7 - Am7 - Dm7 - Cmaj7 pads, a soft bell arp,
sub bass, a gentle kick and hats. The last bar's tail is folded back into the
start so the loop has no click. Needs numpy (+ scipy for speed) and ffmpeg.
Usage: python tools/make_menu_music.py
"""
from __future__ import annotations

import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from make_starter_track import env_adsr, hat, kick, one_pole_lp, saw, supersaw  # noqa: E402

OUT = Path(__file__).resolve().parent.parent / "game" / "audio" / "menu_loop.ogg"
SR = 44100
BPM = 112.0
BEAT = 60.0 / BPM
BARS = 16
LOOP = BARS * 4 * BEAT
TAIL = 3.0

# (bass root, chord tones) as MIDI notes
PROG = [(53, [57, 60, 64, 65]), (57, [57, 60, 64, 67]), (50, [57, 60, 62, 65]), (48, [55, 59, 60, 64])]
ARP = [0, 2, 1, 3, 2, 1, 3, 2]


def midi(n: float) -> float:
    return 440.0 * 2 ** ((n - 69) / 12)


def bell(freq: float, dur: float) -> np.ndarray:
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = np.sin(2 * np.pi * freq * t) + 0.35 * np.sin(2 * np.pi * freq * 2.01 * t) + 0.15 * np.sin(2 * np.pi * freq * 3.98 * t)
    return s * np.exp(-t * 5.0)


def main() -> None:
    n_total = int((LOOP + TAIL) * SR)
    L = np.zeros(n_total)
    R = np.zeros(n_total)

    def add(start: float, sig: np.ndarray, gain: float, pan: float = 0.0) -> None:
        i = int(start * SR)
        sig = sig[: n_total - i]
        L[i:i + len(sig)] += sig * gain * np.sqrt(0.5 * (1 - pan))
        R[i:i + len(sig)] += sig * gain * np.sqrt(0.5 * (1 + pan))

    K, H = kick(), hat()
    for bar in range(BARS):
        root, chord = PROG[bar % 4]
        t0 = bar * 4 * BEAT
        section = bar // 4            # 0 intro-ish, 1-3 fuller
        # Pad (slow attack, warm)
        pad_n = int(4 * BEAT * SR)
        pad = np.zeros(pad_n)
        for note in chord:
            pad += supersaw(midi(note), 4 * BEAT, 900, voices=3, detune=0.3)
        pad *= env_adsr(pad_n, a=0.6, d=1.5, s=0.85, r=0.6)
        add(t0, pad, 0.22)
        # Sub bass on beats 1 and 3
        for b in (0, 2):
            n = int(BEAT * 1.8 * SR)
            sub = np.sin(2 * np.pi * midi(root - 12) * np.arange(n) / SR) * env_adsr(n, a=0.01, d=0.4, s=0.6, r=0.2)
            add(t0 + b * BEAT, sub, 0.32)
        # Bell arp (8ths), slightly swung, panned
        if section >= 1:
            for k in range(8):
                note = chord[ARP[k]] + 12
                swing = 0.04 if k % 2 else 0.0
                add(t0 + (k / 2 + swing) * BEAT, bell(midi(note), 0.9), 0.13, -0.35 if k % 2 else 0.35)
        # Drums: soft kick on 1 and 3, hats on offbeats
        if section >= 1:
            for b in (0, 2):
                add(t0 + b * BEAT, K, 0.38)
            for b in range(4):
                add(t0 + (b + 0.5) * BEAT, H, 0.12, 0.25)
        if section >= 2 and bar % 2 == 1:
            add(t0 + 3.75 * BEAT, H, 0.08, -0.25)

    # Fold the tail into the start for a seamless loop, then soft-limit.
    tail = int(TAIL * SR)
    loop_n = int(LOOP * SR)
    L[:tail] += L[loop_n:loop_n + tail]
    R[:tail] += R[loop_n:loop_n + tail]
    L, R = L[:loop_n], R[:loop_n]
    L = one_pole_lp(np.tanh(L * 1.1), 9000)
    R = one_pole_lp(np.tanh(R * 1.1), 9000)
    peak = max(np.abs(L).max(), np.abs(R).max(), 1e-6)
    pcm = (np.stack([L, R], axis=1) / peak * 0.8 * 32767).astype(np.int16)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        wav_path = Path(td) / "menu.wav"
        with wave.open(str(wav_path), "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav_path),
                        "-af", "loudnorm=I=-18:TP=-2:LRA=9", "-ar", "44100",
                        "-c:a", "libvorbis", "-b:a", "80k", str(OUT)], check=True)
    print(f"menu loop: {LOOP:.1f}s -> {OUT} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    _ = saw  # re-exported helper kept for symmetry with the starter synth
    main()
