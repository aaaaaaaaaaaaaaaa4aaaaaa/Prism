#!/usr/bin/env python3
"""Synthesise the bundled offline starter track ("Prism Drive") and its beatmap.

Everything is generated from code (numpy): kick, clap, hats, sidechained bass,
supersaw arp lead and pad. Because the beatmap is derived from the same score
that renders the audio, every note lands exactly on its sound.

Writes game/beatmaps/<slug>/{audio.ogg,map.json} (+ <slug>_easy|hard|tech|insane).
Needs numpy + ffmpeg. All audio is synthesised here: it is original and safe to ship.

Usage:
  python tools/make_starter_track.py                      # "Prism Drive" (starter_track)
  python tools/make_starter_track.py --preset glass       # "Glass Horizon"
  python tools/make_starter_track.py --preset voltage     # "Voltage Bloom"
"""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import wave
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parent))
from generate_maps import assign_positions, build_map  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "game" / "beatmaps" / "starter_track"

SR = 44100
BPM = 140.0
BEAT = 60.0 / BPM
BARS = 48
LEAD_IN_BEATS = 4                    # one silent-ish bar before the music starts
TOTAL = (BARS * 4 + LEAD_IN_BEATS) * BEAT + 2.5

rng = np.random.default_rng(42)


def t0(bar: int, beat: float = 0.0) -> float:
    return (LEAD_IN_BEATS + bar * 4 + beat) * BEAT


def midi(n: float) -> float:
    return 440.0 * 2 ** ((n - 69) / 12)


def one_pole_lp(x: np.ndarray, cutoff: float) -> np.ndarray:
    a = np.exp(-2 * np.pi * cutoff / SR)
    try:
        from scipy.signal import lfilter
        return lfilter([1 - a], [1, -a], x)
    except ImportError:  # slow fallback
        y = np.empty_like(x)
        acc = 0.0
        for i, v in enumerate(x):
            acc = (1 - a) * v + a * acc
            y[i] = acc
        return y


def saw(freq: float, n: int, phase: float = 0.0) -> np.ndarray:
    t = np.arange(n) / SR
    return 2.0 * ((freq * t + phase) % 1.0) - 1.0


class Mix:
    def __init__(self):
        n = int(TOTAL * SR)
        self.L = np.zeros(n)
        self.R = np.zeros(n)
        self.duck = np.ones(n)

    def add(self, start: float, sig: np.ndarray, gain=1.0, pan=0.0, duck=False):
        i = int(start * SR)
        if i >= len(self.L):
            return
        sig = sig[: len(self.L) - i]
        l = gain * np.sqrt(0.5 * (1 - pan))
        r = gain * np.sqrt(0.5 * (1 + pan))
        target_l = self.L[i:i + len(sig)]
        target_r = self.R[i:i + len(sig)]
        if duck:
            d = self.duck[i:i + len(sig)]
            target_l += sig * l * d
            target_r += sig * r * d
        else:
            target_l += sig * l
            target_r += sig * r


def kick() -> np.ndarray:
    n = int(0.42 * SR)
    t = np.arange(n) / SR
    f = 45 + 95 * np.exp(-t * 28)
    ph = 2 * np.pi * np.cumsum(f) / SR
    body = np.sin(ph) * np.exp(-t * 7.5)
    click = rng.standard_normal(n) * np.exp(-t * 400) * 0.25
    return np.tanh((body + click) * 1.6)


def clap() -> np.ndarray:
    n = int(0.3 * SR)
    t = np.arange(n) / SR
    noise = rng.standard_normal(n)
    noise = noise - one_pole_lp(noise, 900)          # high-pass-ish
    env = np.exp(-t * 22) + 0.6 * np.exp(-((t - 0.012) * 300) ** 2) + 0.5 * np.exp(-((t - 0.024) * 300) ** 2)
    return noise * env * 0.7


def hat(open_: bool = False) -> np.ndarray:
    n = int((0.22 if open_ else 0.06) * SR)
    t = np.arange(n) / SR
    noise = rng.standard_normal(n)
    noise = noise - one_pole_lp(noise, 6000)
    return noise * np.exp(-t * (14 if open_ else 70)) * 0.5


def supersaw(freq: float, dur: float, cutoff: float, voices=5, detune=0.18) -> np.ndarray:
    n = int(dur * SR)
    sig = np.zeros(n)
    for v in range(voices):
        d = (v - (voices - 1) / 2) * detune / voices
        sig += saw(freq * 2 ** (d / 12), n, rng.random())
    sig /= voices
    return one_pole_lp(one_pole_lp(sig, cutoff), cutoff * 1.5)


def env_adsr(n: int, a=0.005, d=0.08, s=0.6, r=0.05) -> np.ndarray:
    t = np.arange(n) / SR
    dur = n / SR
    e = np.where(t < a, t / a, s + (1 - s) * np.exp(-(t - a) / d))
    rel = np.clip((dur - t) / r, 0, 1)
    return e * rel


# Am - F - C - G (i - VI - III - VII), one chord per bar
PROG = [(57, [57, 60, 64]), (53, [53, 57, 60]), (48, [55, 60, 64]), (55, [55, 59, 62])]
ARP = [0, 1, 2, 1, 2, 0, 2, 1]        # chord-tone indices for 8ths
TITLE, ARTIST, SLUG, GENRE = "Prism Drive", "Prism Synth Unit", "starter_track", "Electronic"

# Original tracks rendered by this script (title, artist, slug, genre, bpm, seed, prog, arp).
PRESETS = {
    "drive": ("Prism Drive", "Prism Synth Unit", "starter_track", "Electronic", 140.0, 42, None, None),
    "glass": ("Glass Horizon", "Prism Synth Unit", "starter_glass", "Synthwave", 128.0, 7,
              [(50, [50, 53, 57]), (46, [46, 50, 53]), (53, [53, 57, 60]), (48, [48, 52, 55])],
              [0, 2, 1, 2, 0, 1, 2, 1]),
    "voltage": ("Voltage Bloom", "Prism Synth Unit", "starter_voltage", "DnB", 174.0, 99,
                [(52, [52, 55, 59]), (48, [48, 52, 55]), (55, [55, 59, 62]), (50, [50, 54, 57])],
                [0, 1, 2, 0, 1, 2, 1, 2]),
}


def use_preset(key: str) -> None:
    """Swap the module-level score settings (read by every synth function at call time)."""
    global TITLE, ARTIST, SLUG, GENRE, BPM, BEAT, TOTAL, OUT, PROG, ARP, rng
    title, artist, slug, genre, bpm, seed, prog, arp = PRESETS[key]
    TITLE, ARTIST, SLUG, GENRE = title, artist, slug, genre
    BPM = bpm
    BEAT = 60.0 / BPM
    TOTAL = (BARS * 4 + LEAD_IN_BEATS) * BEAT + 2.5
    OUT = ROOT / "game" / "beatmaps" / slug
    rng = np.random.default_rng(seed)
    if prog:
        PROG = prog
    if arp:
        ARP = arp

SECTIONS = [  # (start_bar, end_bar, name)
    (0, 4, "intro"), (4, 12, "build"), (12, 20, "drop"), (20, 24, "break"),
    (24, 32, "build2"), (32, 44, "drop2"), (44, 48, "outro"),
]


def section(bar: int) -> str:
    for a, b, name in SECTIONS:
        if a <= bar < b:
            return name
    return "outro"


def main() -> None:
    mix = Mix()
    events: list[tuple[float, int, float]] = []   # (time, y_hint, energy)
    K, C, H, HO = kick(), clap(), hat(), hat(True)

    # Sidechain envelope from kick positions first.
    for bar in range(BARS):
        sec = section(bar)
        if sec in ("build", "drop", "build2", "drop2"):
            for b in range(4):
                i = int(t0(bar, b) * SR)
                n = int(0.3 * SR)
                seg = 1 - 0.75 * np.exp(-np.arange(n) / SR * 14)
                mix.duck[i:i + n] = np.minimum(mix.duck[i:i + n], seg[: len(mix.duck[i:i + n])])

    for bar in range(BARS):
        sec = section(bar)
        root, chord = PROG[bar % 4]
        energy = {"intro": 0.2, "build": 0.5, "drop": 0.9, "break": 0.3,
                  "build2": 0.6, "drop2": 1.0, "outro": 0.25}[sec]

        # Pad (every section, quieter in drops)
        pad_n = int(4 * BEAT * SR)
        pad = np.zeros(pad_n)
        for note in chord:
            pad += supersaw(midi(note), 4 * BEAT, 1400, voices=3, detune=0.25)
        pad *= env_adsr(pad_n, a=0.3, d=1.0, s=0.8, r=0.3)
        mix.add(t0(bar), pad, gain=0.16 if sec in ("drop", "drop2") else 0.24, duck=True)

        # Drums
        if sec in ("build", "drop", "build2", "drop2"):
            for b in range(4):
                mix.add(t0(bar, b), K, gain=0.95)
        if sec in ("drop", "drop2", "build2") or (sec == "build" and bar >= 8):
            for b in (1, 3):
                mix.add(t0(bar, b), C, gain=0.55, pan=0.05)
        if sec != "break":
            for b in range(4):
                mix.add(t0(bar, b + 0.5), HO if sec in ("drop", "drop2") else H, gain=0.32, pan=0.3)
            if sec in ("drop", "drop2"):
                for b in range(4):
                    mix.add(t0(bar, b + 0.25), H, gain=0.16, pan=-0.3)
                    mix.add(t0(bar, b + 0.75), H, gain=0.16, pan=-0.3)
        # Snare roll in the last bar of build2
        if sec == "build2" and bar == 31:
            for k in range(16):
                mix.add(t0(bar, k / 4), C, gain=0.2 + 0.03 * k)

        # Bass: offbeat 8ths, sidechained
        if sec in ("build", "drop", "build2", "drop2"):
            for b in range(4):
                n = int(BEAT / 2 * SR)
                s = saw(midi(root - 12), n) * 0.6 + np.sin(2 * np.pi * midi(root - 24) * np.arange(n) / SR)
                s = one_pole_lp(s, 600) * env_adsr(n, a=0.004, d=0.1, s=0.7, r=0.03)
                mix.add(t0(bar, b + 0.5), s, gain=0.55, duck=True)

        # Arp lead (8ths), supersaw
        if sec in ("drop", "drop2", "build2", "break"):
            for k in range(8):
                note = chord[ARP[k]] + 12 + (12 if sec == "drop2" and k % 4 == 3 else 0)
                dur = BEAT / 2
                n = int(dur * SR)
                cutoff = 2600 if sec in ("drop", "drop2") else 1500
                s = supersaw(midi(note), dur, cutoff) * env_adsr(n, a=0.003, d=0.09, s=0.45, r=0.03)
                pan = -0.25 if k % 2 else 0.25
                if sec == "break" and k % 2:
                    continue
                mix.add(t0(bar, k / 2), s, gain=0.3, pan=pan, duck=True)

        # ---- Beatmap events derived from the score ----
        if sec == "intro":
            for b in (0, 2):
                events.append((t0(bar, b), 1, energy))
        elif sec in ("build", "outro"):
            for b in range(4):
                events.append((t0(bar, b), 0 if b % 2 == 0 else 1, energy))
            if sec == "build" and bar >= 10:
                events.append((t0(bar, 3.5), 1, energy))
        elif sec == "break":
            for k in range(0, 8, 2):
                events.append((t0(bar, k / 2), 2, energy))
        elif sec == "build2":
            for k in range(0, 8, 2):
                events.append((t0(bar, k / 2), 2 if k % 4 else 0, energy))
            if bar == 31:
                for k in range(8):
                    events.append((t0(bar, 2 + k / 4 + 0.25), 1, 1.0))
        else:  # drops: lead 8ths, kick accents on the downbeat
            steps = range(8) if sec == "drop2" else (0, 2, 4, 6, 7)
            for k in steps:
                y = 0 if k in (0, 4) else (1 if k % 2 == 0 else 2)
                events.append((t0(bar, k / 2), y, energy))
            if sec == "drop2" and bar % 4 == 3:
                for k in range(4):
                    events.append((t0(bar, 3 + k / 4 + 0.25), 2, 1.0))

    # Master: soft clip + normalise
    L = np.tanh(mix.L * 0.9)
    R = np.tanh(mix.R * 0.9)
    peak = max(np.abs(L).max(), np.abs(R).max(), 1e-6)
    L, R = L / peak * 0.89, R / peak * 0.89
    fade = int(1.5 * SR)
    L[-fade:] *= np.linspace(1, 0, fade)
    R[-fade:] *= np.linspace(1, 0, fade)
    pcm = (np.stack([L, R], axis=1) * 32767).astype(np.int16)

    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        wav_path = Path(td) / "starter.wav"
        with wave.open(str(wav_path), "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes(pcm.tobytes())
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav_path),
                        "-af", "loudnorm=I=-14:TP=-1.5:LRA=11", "-ar", "44100",
                        "-c:a", "libvorbis", "-b:a", "96k", str(OUT / "audio.ogg")], check=True)

    # Dedupe, then turn the score into an osu!-like object list so the shared
    # difficulty recipes (Easy / Medium / Hard / Tech) and hold notes apply.
    seen = {}
    for t, y, e in events:
        key = round(t, 4)
        if key not in seen:
            seen[key] = (t, y, e)
    ev = sorted(seen.values())
    row_of = {round(t, 3): y for t, y, _ in ev}
    energy_of = {round(t, 3): e for t, _, e in ev}
    objects = []
    for t, y, e in ev:
        bar = int((t / BEAT - LEAD_IN_BEATS) // 4)
        sec = section(max(bar, 0))
        ms = t * 1000.0
        if sec == "break":                       # sustained pads -> 2-beat holds
            objects.append((ms, 256, 320 - y * 128, 2, ms + BEAT * 2000.0, 1))
        elif sec == "drop2" and int(round(t / BEAT * 2)) % 8 == 7:   # quick repeats (Tech rhythm)
            objects.append((ms, 256, 320 - y * 128, 2, ms + BEAT * 500.0, 2))
        else:
            objects.append((ms, 256, 320 - y * 128, 1, ms, 1))
    fake_osu = {"objects": objects}

    from covers import procedural_cover
    from generate_maps import positions_for
    from osu_format import DIFFICULTIES, build_events
    (OUT / "cover.jpg").write_bytes(procedural_cover("prism drive starter" if SLUG == "starter_track" else TITLE.lower()))
    meta = dict(source="Bundled (original)", creator="Prism", set_key=SLUG)
    folders = {"Medium": OUT}
    for d in ("easy", "hard", "tech", "insane"):
        (OUT.parent / f"{SLUG}_{d}").mkdir(parents=True, exist_ok=True)
        folders[d.capitalize()] = OUT.parent / f"{SLUG}_{d}"
    for d_i, spec in enumerate(DIFFICULTIES):
        name = spec[0]
        evs = build_events(fake_osu, BPM, spec)
        times = [e[0] for e in evs]
        holds = [e[1] for e in evs]
        rows = [row_of.get(round(t, 3), 1) for t in times]
        energy = [energy_of.get(round(t, 3), 0.8) for t in times]
        positions = positions_for(spec, times, rows, energy, BPM, seed=2026 + d_i)
        data = build_map(TITLE, ARTIST, BPM, times, positions, TOTAL,
                         preview_s=t0(12), approach_ms=spec[5], version=name, holds=holds, **meta)
        data["genre"] = GENRE
        data["license"] = "Original composition, synthesised by tools/make_starter_track.py"
        if folders[name] == OUT:
            data["cover"] = "cover.jpg"
        else:
            data["audio"] = f"../{SLUG}/audio.ogg"
            data["cover"] = f"../{SLUG}/cover.jpg"
        (folders[name] / "map.json").write_text(json.dumps(data, indent=1))
        print(f"{SLUG} {name}: {len(times)} notes ({sum(1 for h in holds if h)} holds), {data['difficulty']} stars")


if __name__ == "__main__":
    import argparse
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--preset", choices=sorted(PRESETS), default="drive")
    use_preset(ap.parse_args().preset)
    main()
