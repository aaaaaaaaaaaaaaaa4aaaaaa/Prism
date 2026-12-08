#!/usr/bin/env python3
"""Turn audio files into playable Prism 3x3 beatmaps.

Pipeline per track:
  1. pydub/ffmpeg decodes the source (mp3/ogg/...) and re-encodes a compact
     96 kbps Vorbis `audio.ogg` for the game.
  2. librosa estimates the global BPM + beat grid, splits harmonic/percussive
     content and detects strong onsets in both.
  3. Onsets are snapped to a 1/4-beat grid, thinned by local energy (calm parts
     get fewer notes, choruses get streams) and capped in density.
  4. Spectral centroid picks the row (y: 0 = bass, 1 = mid, 2 = high synth/vocal);
     a phrase-based pattern generator picks columns (sweeps, corners, zig-zags,
     ring spins and chorus jump streams) with anti-teleport limits between
     rapid notes.
  5. A star rating (1.0 - 10.0) is computed from note density and movement.

When fetch_songs.py supplies an osu! difficulty (.osu), the note timestamps
come from its [HitObjects] (human-mapped rhythm, thinned to the target
density) and BPM/offset from its [TimingPoints]; the 3x3 positions are still
generated fresh by the pattern engine below.

Every track gets four difficulties (Easy, Medium, Hard and Tech; Tech uses
slider ends/repeats for irregular rhythm and off-grid half-cell positions;
long sliders become hold notes), audio normalised to
-14 LUFS with ffmpeg loudnorm, a cover.jpg (the song's artwork, or a procedural
neon cover when it has none), and game/beatmaps/manifest.json indexes all maps.

Output: <out>/<slug>_<diff>/map.json + audio.ogg, <out>/manifest.json

Usage:
  python tools/generate_maps.py --input build/downloads --output game/beatmaps
  python tools/generate_maps.py --input song.mp3 --output game/beatmaps
"""
from __future__ import annotations

import argparse
import json
import math
import random
import re
import sys
import tempfile
import unicodedata
from pathlib import Path

AUDIO_EXTS = {".mp3", ".ogg", ".wav", ".flac", ".m4a", ".opus", ".mp4", ".aac"}
ANALYSIS_SR = 22050
HOP = 512


# --------------------------------------------------------------------------- helpers

def slugify(text: str, fallback: str = "track") -> str:
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()
    text = re.sub(r"[^a-zA-Z0-9]+", "_", text).strip("_").lower()
    return text[:60] or fallback


def parse_artist_title(stem: str) -> tuple[str, str]:
    """'Artist - Title [extra]' -> (Artist, Title)."""
    s = stem.replace("_", " ")
    s = re.sub(r"\s+", " ", s).strip()
    s = re.sub(r"\[(?!nightcore)[^\]]*\]", "", s, flags=re.I).strip()
    for sep in (" - ", " – ", " — ", " -", "- "):
        if sep in s:
            a, t = s.split(sep, 1)
            if a.strip() and t.strip():
                return a.strip(), t.strip()
    return "Unknown Artist", s or "Untitled"


# --------------------------------------------------------------------------- patterns

RING = [(0, 0), (1, 0), (2, 0), (2, 1), (2, 2), (1, 2), (0, 2), (0, 1)]  # border cells, loop
CORNERS = [(0, 0), (2, 2), (0, 2), (2, 0)]


def _cheb(a, b):
    return max(abs(a[0] - b[0]), abs(a[1] - b[1]))


def _step_toward(prev, target, max_step):
    """Move from prev toward target by at most max_step cells on each axis."""
    x = prev[0] + max(-max_step, min(max_step, target[0] - prev[0]))
    y = prev[1] + max(-max_step, min(max_step, target[1] - prev[1]))
    return (x, y)


def assign_positions(times: list[float], y_hints: list[int], energy: list[float],
                     bpm: float, seed: int = 0) -> list[tuple[int, int]]:
    """Ergonomic Rhythia-style 3x3 placement.

    times    – note times in seconds (sorted)
    y_hints  – preferred row per note (0 bass .. 2 high)
    energy   – 0..1 loudness context per note (drives pattern choice)
    """
    rng = random.Random(seed)
    beat = 60.0 / max(bpm, 1.0)
    out: list[tuple[int, int]] = []
    prev = (1, 1)
    pattern = "sweep"
    phase = 0
    direction = 1
    phrase_left = 0
    ring_i = rng.randrange(len(RING))

    for i, t in enumerate(times):
        gap = t - times[i - 1] if i else 10.0
        e = energy[i]
        hint = y_hints[i]

        # Start a new phrase after a pause or when the current one is used up.
        if phrase_left <= 0 or gap > beat * 1.9:
            if e > 0.72:
                choices = ["jumps", "zigzag", "ring", "corners"]
                weights = [3, 3, 2, 2]
            elif e > 0.4:
                choices = ["sweep", "zigzag", "ring", "corners"]
                weights = [3, 2, 2, 2]
            else:
                choices = ["sweep", "corners", "hold"]
                weights = [4, 2, 1]
            new = rng.choices(choices, weights)[0]
            if new == pattern and rng.random() < 0.6:
                new = rng.choices(choices, weights)[0]
            pattern = new
            phrase_left = rng.choice([4, 6, 8, 8])
            phase = 0
            direction = rng.choice([-1, 1])
            # Continue the ring from the nearest border cell to avoid a jump.
            ring_i = min(range(len(RING)), key=lambda k: _cheb(RING[k], prev))

        if pattern == "sweep":
            x = prev[0] + direction
            if x < 0 or x > 2:
                direction = -direction
                x = prev[0] + direction
            cand = (x, hint)
        elif pattern == "zigzag":
            x = prev[0] + direction
            if x < 0 or x > 2:
                direction = -direction
                x = prev[0] + direction
            y = 2 if prev[1] <= 1 and phase % 2 == 0 else 0
            if hint == 1 and rng.random() < 0.3:
                y = 1
            cand = (x, y)
        elif pattern == "ring":
            ring_i = (ring_i + direction) % len(RING)
            cand = RING[ring_i]
        elif pattern == "corners":
            # Corner on the side the sound lives on (low -> bottom row, high -> top).
            row = 0 if hint == 0 else (2 if hint == 2 else rng.choice([0, 2]))
            col = 2 if prev[0] <= 1 and phase % 2 == 0 else 0
            if prev[0] == 1:
                col = rng.choice([0, 2])
            cand = (col, row)
        elif pattern == "jumps":
            col = 0 if prev[0] >= 1 else 2
            cand = (col, hint)
        else:  # hold: stay near the middle and follow the melody
            cand = (1 if rng.random() < 0.6 else prev[0], hint)

        # Anti-teleport limits between rapid notes.
        if gap < 0.13:
            cand = _step_toward(prev, cand, 1) if _cheb(prev, cand) > 1 else cand
            if cand == prev and gap < 0.09:
                pass  # stacked notes are fine for very fast bursts
        elif gap < 0.2:
            if _cheb(prev, cand) > 1:
                cand = _step_toward(prev, cand, 1)
        elif gap < 0.32:
            if _cheb(prev, cand) > 2:
                cand = _step_toward(prev, cand, 2)
        # Avoid boring repeats on slower notes.
        if cand == prev and gap >= 0.2:
            cand = ((cand[0] + rng.choice([-1, 1])) % 3, cand[1])
            if _cheb(prev, cand) > 1 and gap < 0.32:
                cand = (1, cand[1])

        cand = (max(0, min(2, cand[0])), max(0, min(2, cand[1])))
        out.append(cand)
        prev = cand
        phase += 1
        phrase_left -= 1
    return out


TECH_PATTERNS = ["micro_spiral", "half_zigzag", "cross_jumps", "snake", "reversal"]


# --------------------------------------------------------------------------- phrasing
#
# Music moves in 4-bar phrases (16 beats). Each phrase is classed by its loudness
# relative to the rest of the song: quiet phrases (verses, breakdowns) are thinned
# onto the beat grid so they breathe; loud phrases (drops, choruses) get one clean
# geometric shape per bar, repeated, so the player reads a pattern, not a spray.

PHRASE_BEATS = 16
BAR_BEATS = 4
# Big shapes for normal spacing, compact ones (one cell per step) for fast notes.
SHAPES_BIG = {
    "square": [(0, 0), (2, 0), (2, 2), (0, 2)],
    "triangle": [(0, 0), (2, 0), (1, 2)],
    "hourglass": [(0, 0), (2, 0), (0, 2), (2, 2)],
    "bounce": [(0, 1), (2, 1)],
}
SHAPES_SMALL = {
    "diamond": [(1, 0), (2, 1), (1, 2), (0, 1)],
    "box": [(0, 0), (1, 0), (1, 1), (0, 1)],
    "box_r": [(1, 1), (2, 1), (2, 2), (1, 2)],
    "zigzag": [(0, 0), (1, 1), (2, 0), (1, 1)],
}


def phrase_index(t: float, bpm: float, grid0: float) -> tuple[int, int]:
    """(phrase number, bar number) of a time on the song's beat grid."""
    beat = (t - grid0) * bpm / 60.0
    return int(beat // PHRASE_BEATS), int(beat // BAR_BEATS)


def phrase_classes(times: list[float], energy: list[float], bpm: float, grid0: float) -> list[str]:
    """'quiet' / 'mid' / 'loud' per note, from its phrase's mean loudness vs the song."""
    if not times:
        return []
    by_phrase: dict[int, list[float]] = {}
    for t, e in zip(times, energy):
        by_phrase.setdefault(phrase_index(t, bpm, grid0)[0], []).append(e)
    means = sorted(sum(v) / len(v) for v in by_phrase.values())
    lo = means[len(means) // 3]
    hi = means[(2 * len(means)) // 3]
    cls = {}
    for k, v in by_phrase.items():
        m = sum(v) / len(v)
        cls[k] = "quiet" if m < lo else ("loud" if m >= hi and hi > lo else "mid")
    return [cls[phrase_index(t, bpm, grid0)[0]] for t in times]


def thin_quiet_phrases(events: list[tuple[float, float]], classes: list[str], bpm: float,
                       grid0: float, keep_division: float) -> tuple[list, list]:
    """In quiet phrases keep only notes near the beat grid (keep_division beats,
    e.g. 1.0 = on the beat, 0.5 = beats and offbeats). Holds always stay, and a
    phrase never drops below 4 notes."""
    beat = 60.0 / max(bpm, 1.0)
    keep = []
    counts: dict[int, int] = {}
    for (t, h), c in zip(events, classes):
        counts[phrase_index(t, bpm, grid0)[0]] = counts.get(phrase_index(t, bpm, grid0)[0], 0) + 1
    for (t, h), c in zip(events, classes):
        if c != "quiet" or h > 0:
            keep.append(True)
            continue
        pos = (t - grid0) / beat / keep_division
        near = abs(pos - round(pos)) * keep_division * beat <= 0.035 + 0.06 * beat
        keep.append(near)
    # Never gut a phrase completely.
    by_p: dict[int, list[int]] = {}
    for i, (t, _) in enumerate(events):
        by_p.setdefault(phrase_index(t, bpm, grid0)[0], []).append(i)
    for idxs in by_p.values():
        kept = [i for i in idxs if keep[i]]
        if len(kept) < 4:
            for i in idxs[: max(4, len(kept))]:
                keep[i] = True
    ev = [e for e, k in zip(events, keep) if k]
    cl = [c for c, k in zip(classes, keep) if k]
    return ev, cl


def apply_phrase_shapes(times: list[float], positions: list, classes: list[str], bpm: float,
                        grid0: float, seed: int) -> list:
    """Loud phrases: one shape per 2 bars, walked vertex by vertex, starting at the
    vertex nearest the previous note; the second bar repeats it mirrored."""
    rng = random.Random(seed * 31 + 5)
    out = list(positions)
    shape: list = []
    vi = 0
    cur_block = None
    mirror = False
    for i, t in enumerate(times):
        if classes[i] != "loud":
            cur_block = None
            continue
        _, bar = phrase_index(t, bpm, grid0)
        block = bar // 2
        prev = out[i - 1] if i else (1, 1)
        if block != cur_block:
            cur_block = block
            gaps = [times[j + 1] - times[j] for j in range(i, min(i + 8, len(times) - 1))]
            fast = bool(gaps) and sorted(gaps)[len(gaps) // 2] < 0.2
            pool = SHAPES_SMALL if fast else SHAPES_BIG
            shape = pool[rng.choice(sorted(pool))]
            vi = min(range(len(shape)), key=lambda k: _cheb(shape[k], prev) + (0.5 if shape[k] == prev else 0))
            mirror = False
        elif bar % 2 == 1 and not mirror:
            mirror = True
            shape = [(2 - x, y) for x, y in shape]
        out[i] = shape[vi % len(shape)]
        vi += 1
    return fix_teleports(times, out)


def fix_teleports(times: list[float], pos: list) -> list:
    """Same anti-teleport limits as assign_positions, applied after shaping."""
    out = list(pos)
    for i in range(1, len(out)):
        gap = times[i] - times[i - 1]
        prev, cand = out[i - 1], out[i]
        if gap < 0.2 and _cheb(prev, cand) > 1:
            out[i] = _step_toward(prev, cand, 1)
        elif gap < 0.32 and _cheb(prev, cand) > 2:
            out[i] = _step_toward(prev, cand, 2)
    return out


def positions_for(spec: tuple, times, rows, energy, bpm, seed: int, classes=None, grid0: float = 0.0):
    """Placement by recipe style: normal flow, tech (off-grid), or insane (jump-heavy)."""
    style = int(spec[6])
    if style == 1:
        return assign_positions_tech(times, rows, energy, bpm, seed=seed)
    if style == 2:  # treat every phrase as high energy: jumps, zigzags, corners
        return assign_positions(times, rows, [max(e, 0.9) for e in energy], bpm, seed=seed)
    pos = assign_positions(times, rows, energy, bpm, seed=seed)
    if classes:
        pos = apply_phrase_shapes(times, pos, classes, bpm, grid0, seed)
    return pos


def assign_positions_tech(times: list[float], y_hints: list[int], energy: list[float],
                          bpm: float, seed: int = 0) -> list[tuple[float, float]]:
    """Technical placement: off-grid (half-cell) positions, tight micro spirals,
    direction reversals, snake paths and cross jumps. Coordinates stay in [0, 2]."""
    rng = random.Random(seed * 31 + 5)
    beat = 60.0 / max(bpm, 1.0)
    out: list[tuple[float, float]] = []
    px, py = 1.0, 1.0
    pattern, left, k = "snake", 0, 0
    cx, cy, ang, direction = 1.0, 1.0, 0.0, 1
    for i, t in enumerate(times):
        gap = t - times[i - 1] if i else 10.0
        if left <= 0 or gap > beat * 1.9:
            pattern = rng.choice(TECH_PATTERNS if energy[i] > 0.35 else ["snake", "half_zigzag", "micro_spiral"])
            left = rng.choice([4, 6, 8])
            k = 0
            cx = min(1.5, max(0.5, px + rng.choice([-0.5, 0.0, 0.5])))
            cy = min(1.5, max(0.5, py + rng.choice([-0.5, 0.0, 0.5])))
            ang = rng.random() * math.tau
            direction = rng.choice([-1, 1])
        if pattern == "micro_spiral":
            ang += direction * math.tau / 6
            r = 0.5 + 0.15 * (k % 2)
            nx, ny = cx + math.cos(ang) * r, cy + math.sin(ang) * r
        elif pattern == "half_zigzag":
            nx = px + 0.5 * direction
            if nx < 0 or nx > 2:
                direction = -direction
                nx = px + 0.5 * direction
            ny = (y_hints[i] if k % 2 == 0 else 1) * 1.0 + (0.5 if k % 2 else 0.0) * (1 if py < 1 else -1)
        elif pattern == "cross_jumps":
            corners = [(0.0, 0.0), (2.0, 2.0), (2.0, 0.0), (0.0, 2.0)]
            nx, ny = corners[k % 4] if gap >= 0.24 else (px + (0.5 if px < 1 else -0.5), py)
        elif pattern == "reversal":
            step = 0.5 if gap < 0.2 else 1.0
            sign = 1 if (k // 2) % 2 == 0 else -1
            nx, ny = px + step * sign * direction, py + (0.5 if k % 3 == 0 else 0.0) * sign
        else:  # snake: wander through the half-grid, biased toward the spectral row
            target_y = y_hints[i] * 1.0
            nx = px + rng.choice([-0.5, 0.5])
            ny = py + max(-0.5, min(0.5, target_y - py))
        nx = round(min(2.0, max(0.0, nx)) * 2) / 2
        ny = round(min(2.0, max(0.0, ny)) * 2) / 2
        # Anti-teleport for rapid notes: at most 0.75 cells apart under 180 ms.
        d = math.hypot(nx - px, ny - py)
        limit = 0.75 if gap < 0.18 else (1.6 if gap < 0.3 else 3.0)
        if d > limit and d > 0:
            nx = round((px + (nx - px) * limit / d) * 2) / 2
            ny = round((py + (ny - py) * limit / d) * 2) / 2
            if math.hypot(nx - px, ny - py) > limit:  # rounding can overshoot: one half-cell step
                nx = px + math.copysign(0.5, nx - px) if nx != px else px
                ny = py + math.copysign(0.5, ny - py) if ny != py else py
        if (nx, ny) == (px, py) and gap >= 0.15:
            nx = round(min(2.0, max(0.0, px + (0.5 if px < 1.5 else -0.5))) * 2) / 2
        out.append((nx, ny))
        px, py = nx, ny
        k += 1
        left -= 1
    return out


# --------------------------------------------------------------------------- difficulty

def star_rating(notes: list[dict]) -> float:
    """Objective 1.0 - 10.0 rating from density and cursor travel speed."""
    if len(notes) < 2:
        return 1.0
    ts = [n["time_ms"] / 1000.0 for n in notes]
    dur = max(ts[-1] - ts[0], 1.0)
    nps = len(ts) / dur
    # Peak density over 5 s windows.
    peak = 0.0
    j = 0
    for i in range(len(ts)):
        while ts[i] - ts[j] > 5.0:
            j += 1
        peak = max(peak, (i - j + 1) / 5.0)
    # Movement speed in cells / second between consecutive notes.
    speeds = []
    for a, b in zip(notes, notes[1:]):
        gap = (b["time_ms"] - a["time_ms"]) / 1000.0
        if 0 < gap < 1.0:
            d = math.hypot(b["x"] - a["x"], b["y"] - a["y"])
            speeds.append(d / max(gap, 0.06))
    speed = sum(speeds) / len(speeds) if speeds else 0.0
    hold_s = sum(n.get("hold_ms", 0) for n in notes) / 1000.0
    off_grid = sum(1 for n in notes if float(n["x"]) % 1 or float(n["y"]) % 1) / len(notes)
    raw = 0.55 * nps + 0.2 * peak + 0.25 * speed + 0.6 * hold_s / dur + 1.2 * off_grid
    star = 1.0 + 9.0 * (1.0 - math.exp(-raw / 8.0))
    return round(max(1.0, min(10.0, star)), 1)


def build_map(title: str, artist: str, bpm: float, times: list[float],
              positions: list[tuple[int, int]], duration_s: float,
              preview_s: float | None = None, approach_ms: int = 750,
              source: str | None = None, version: str = "Normal",
              creator: str = "Prism Auto-Mapper", set_key: str | None = None,
              offset_ms: int = 0, holds: list[float] | None = None) -> dict:
    notes = []
    for i, (t, p) in enumerate(zip(times, positions)):
        x, y = p
        n = {"time_ms": int(round(t * 1000)),
             "x": int(x) if float(x).is_integer() else round(float(x), 2),
             "y": int(y) if float(y).is_integer() else round(float(y), 2)}
        if holds and holds[i] > 0:
            n["hold_ms"] = int(round(holds[i] * 1000))
        notes.append(n)
    data = {
        "title": title,
        "artist": artist,
        "version": version,
        "creator": creator,
        "set_key": set_key or slugify(f"{artist}_{title}"),
        "bpm": round(float(bpm), 2),
        "offset_ms": int(offset_ms),
        "approach_time_ms": int(approach_ms),
        "difficulty": star_rating(notes),
        "duration_ms": int(round(duration_s * 1000)),
        "preview_ms": int(round((preview_s if preview_s is not None else duration_s * 0.35) * 1000)),
        "note_count": len(notes),
        "notes": notes,
    }
    if source:
        data["source"] = source
    return data


# --------------------------------------------------------------------------- analysis

def load_features(wav_path: Path) -> dict:
    """Audio features shared by both mapping modes."""
    import librosa
    import numpy as np

    y, sr = librosa.load(str(wav_path), sr=ANALYSIS_SR, mono=True)
    duration = len(y) / sr
    if duration < 20:
        raise ValueError(f"track too short ({duration:.1f}s)")
    centroid = librosa.feature.spectral_centroid(y=y, sr=sr, hop_length=HOP)[0]
    rms = librosa.feature.rms(y=y, hop_length=HOP)[0]
    win = max(1, int(2.0 * sr / HOP))
    rms_s = np.convolve(rms, np.ones(win) / win, mode="same")
    lo, hi = np.percentile(rms_s, 10), np.percentile(rms_s, 95)
    energy = np.clip((rms_s - lo) / max(hi - lo, 1e-9), 0, 1)
    preview_frame = int(np.argmax(rms_s[: max(1, int(len(rms_s) * 0.8))]))
    preview = max(0.0, librosa.frames_to_time(preview_frame, sr=sr, hop_length=HOP) - 4.0)
    return {"y": y, "sr": sr, "duration": duration, "centroid": centroid,
            "energy": energy, "preview": float(preview), "nframes": len(rms)}


def _frame(feat: dict, t: float) -> int:
    return int(min(max(t * feat["sr"] / HOP, 0), feat["nframes"] - 1))


def hints_for(feat: dict, times: list[float]) -> tuple[list[int], list[float]]:
    """Row per note from the spectral centroid (0 bass .. 2 high) + loudness context."""
    import numpy as np

    if not times:
        return [], []
    cvals = np.array([feat["centroid"][_frame(feat, t)] for t in times])
    q1, q2 = np.percentile(cvals, [33, 66])
    rows = [0 if c <= q1 else (1 if c <= q2 else 2) for c in cvals]
    return rows, [float(feat["energy"][_frame(feat, t)]) for t in times]


def onset_times(feat: dict) -> tuple[float, list[float]]:
    """Detect BPM and strong onsets (used when there is no human .osu map)."""
    import librosa
    import numpy as np

    y, sr, duration = feat["y"], feat["sr"], feat["duration"]
    energy = feat["energy"]
    y_h, y_p = librosa.effects.hpss(y)
    env_p = librosa.onset.onset_strength(y=y_p, sr=sr, hop_length=HOP)
    env_h = librosa.onset.onset_strength(y=y_h, sr=sr, hop_length=HOP)
    tempo, beat_frames = librosa.beat.beat_track(onset_envelope=env_p, sr=sr, hop_length=HOP)
    bpm = float(np.atleast_1d(tempo)[0]) if np.size(tempo) else 120.0
    if not (60 <= bpm <= 220):
        bpm = 120.0
    while bpm < 90:  # prefer the fast interpretation (nightcore is fast)
        bpm *= 2
    beat_times = librosa.frames_to_time(beat_frames, sr=sr, hop_length=HOP)
    period = 60.0 / bpm
    if len(beat_times) >= 2:
        grid = []
        for a, b in zip(beat_times, beat_times[1:]):
            for k in range(4):
                grid.append(a + (b - a) * k / 4)
        t = beat_times[-1]
        while t < duration:
            grid.append(t)
            t += period / 4
        t = beat_times[0] - period / 4
        while t > 0:
            grid.insert(0, t)
            t -= period / 4
        grid = np.array(grid)
    else:
        grid = np.arange(0, duration, period / 4)

    def norm(v):
        v = np.asarray(v, dtype=float)
        hi = np.percentile(v, 99) if v.size else 1.0
        return np.clip(v / max(hi, 1e-9), 0, 1)

    env_pn, env_hn = norm(env_p), norm(env_h)
    cands = []
    for f in librosa.onset.onset_detect(onset_envelope=env_p, sr=sr, hop_length=HOP, units="frames"):
        cands.append((librosa.frames_to_time(f, sr=sr, hop_length=HOP), float(env_pn[min(f, len(env_pn) - 1)])))
    for f in librosa.onset.onset_detect(onset_envelope=env_h, sr=sr, hop_length=HOP, units="frames"):
        cands.append((librosa.frames_to_time(f, sr=sr, hop_length=HOP), float(env_hn[min(f, len(env_hn) - 1)]) * 0.85))
    for bt in beat_times:
        cands.append((float(bt), 0.45 + 0.4 * float(env_pn[min(_frame(feat, bt), len(env_pn) - 1)])))
    snapped: dict[float, float] = {}
    for t, s in cands:
        i = int(np.argmin(np.abs(grid - t)))
        if abs(grid[i] - t) <= 0.07:
            t = float(grid[i])
        key = round(t, 3)
        snapped[key] = max(snapped.get(key, 0.0), s)
    chosen: list[float] = []
    for t, s in sorted(snapped.items(), key=lambda kv: -kv[1]):
        if s < 0.18 or t < 0.8 or t > duration - 0.5:
            continue
        e = float(energy[_frame(feat, t)])
        gap = max(period / 4, 0.11) if e > 0.75 else max(period / 2, 0.16) if e > 0.45 else max(period, 0.28) if e > 0.15 else max(period * 2, 0.5)
        if s < 0.35 and e < 0.3:
            continue
        if any(abs(t - c) < gap for c in chosen):
            continue
        chosen.append(t)
    return bpm, sorted(chosen)


# --------------------------------------------------------------------------- audio + io

def encode_audio(src: Path, ogg_out: Path, wav_out: Path) -> None:
    """96 kbps Vorbis normalised to -14 LUFS, plus a mono analysis wav."""
    import subprocess

    # Fade the last 1.5 s so clips that stop abruptly never end in a hard cut.
    af = "loudnorm=I=-14:TP=-1.5:LRA=11"
    try:
        dur = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                                    "-of", "csv=p=0", str(src)], capture_output=True, text=True).stdout.strip())
        if dur > 6.0:
            af += f",afade=t=out:st={dur - 1.5:.3f}:d=1.5"
    except ValueError:
        pass
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(src), "-vn",
                    "-af", af, "-ar", "44100", "-ac", "2",
                    "-c:a", "libvorbis", "-b:a", "96k", str(ogg_out)], check=True)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(ogg_out), "-ac", "1",
                    "-ar", str(ANALYSIS_SR), str(wav_out)], check=True)


def read_tags(path: Path) -> tuple[str | None, str | None]:
    try:
        import mutagen

        f = mutagen.File(str(path), easy=True)
        if f is None or not f.tags:
            return None, None
        return (f.tags.get("artist") or [None])[0], (f.tags.get("title") or [None])[0]
    except Exception:
        return None, None


def collect_inputs(inp: Path) -> list[dict]:
    if inp.is_file():
        return [{"file": str(inp)}]
    manifest = inp / "manifest.json"
    if manifest.exists():
        try:
            entries = json.loads(manifest.read_text())
            return [e for e in entries if Path(e.get("file", "")).exists()]
        except (json.JSONDecodeError, OSError):
            pass
    items = []
    for p in sorted(inp.rglob("*")):
        if p.suffix.lower() not in AUDIO_EXTS:
            continue
        item = {"file": str(p)}
        side = p.with_suffix(".json")   # optional "<song>.json": title, artist, genre, source
        if side.exists():
            try:
                meta = json.loads(side.read_text(encoding="utf-8"))
                if isinstance(meta, dict):
                    item.update({k: str(v) for k, v in meta.items()
                                 if k in ("title", "artist", "genre", "source", "creator") and v})
            except (json.JSONDecodeError, OSError) as exc:
                print(f"[generate_maps] ignoring {side.name}: {exc}", file=sys.stderr)
        for ext in (".jpg", ".jpeg", ".png"):   # optional "<song>.jpg" cover art
            if p.with_suffix(ext).exists():
                item["cover_file"] = str(p.with_suffix(ext))
                break
        items.append(item)
    return items




def cover_bytes(item: dict, set_key: str) -> bytes:
    """Extracted artwork (already optimised by fetch_songs.py), else a procedural neon cover."""
    from covers import optimize_cover, procedural_cover

    path = item.get("cover_file")
    if path and Path(path).exists():
        jpg = optimize_cover(Path(path).read_bytes())
        if jpg:
            return jpg
    return procedural_cover(set_key)


def write_index(out: Path) -> list[dict]:
    """game/beatmaps/manifest.json: one line per playable map, used to dedupe runs."""
    rows = []
    for mp in sorted(out.glob("*/map.json")):
        try:
            m = json.loads(mp.read_text())
        except (OSError, ValueError):
            continue
        rows.append({"id": mp.parent.name, "set_key": m.get("set_key", mp.parent.name),
                     "title": m.get("title"), "artist": m.get("artist"), "version": m.get("version", ""),
                     "difficulty": m.get("difficulty"), "bpm": m.get("bpm"), "notes": len(m.get("notes", [])),
                     "genre": m.get("genre", ""), "cover": m.get("cover", ""), "source": m.get("source", "")})
    (out / "manifest.json").write_text(json.dumps(rows, indent=2, ensure_ascii=False))
    return rows


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--input", "-i", default="build/downloads", help="audio file or folder (with optional manifest.json)")
    ap.add_argument("--output", "-o", default="game/beatmaps", help="beatmap output root")
    ap.add_argument("--approach", type=int, default=750, help="approach_time_ms written to each map")
    ap.add_argument("--max-songs", type=int, default=50)
    args = ap.parse_args(argv)

    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from osu_format import DIFFICULTIES, build_events, main_bpm, object_rows, parse_osu

    inp, out = Path(args.input), Path(args.output)
    out.mkdir(parents=True, exist_ok=True)
    items = collect_inputs(inp) if inp.exists() else []
    existing = {r["set_key"] for r in write_index(out)}
    if not items:
        print(f"[generate_maps] no audio found in {inp}; nothing to do (starter_track still ships).")
        return 0

    made = 0
    for n, item in enumerate(items[: args.max_songs]):
        src = Path(item["file"])
        osu = None
        if item.get("osu_file") and Path(item["osu_file"]).exists():
            osu = parse_osu(Path(item["osu_file"]).read_text(encoding="utf-8", errors="replace"))
            if not osu["objects"]:
                osu = None
        artist, title = item.get("artist"), item.get("title")
        if not (artist and title):
            ta, tt = read_tags(src)
            pa, pt = parse_artist_title(src.stem)
            artist, title = artist or ta or pa, title or tt or pt
        set_key = slugify(f"{artist}_{title}", fallback=f"track_{n}")
        if set_key in existing or set_key == "starter_track":
            print(f"[generate_maps] SKIP {title}: already in {out}")
            continue
        existing.add(set_key)
        written: list[Path] = []
        try:
            with tempfile.TemporaryDirectory() as td:
                ogg = Path(td) / "audio.ogg"
                wav = Path(td) / "analysis.wav"
                encode_audio(src, ogg, wav)
                feat = load_features(wav)
                grid0 = 0.0
                if osu:
                    bpm, grid0_ms = main_bpm(osu)  # object times are absolute, so offset_ms stays 0
                    grid0 = grid0_ms / 1000.0
                    raw_times = [t / 1000.0 for t, *_ in osu["objects"]]
                    mode = f"osu! [{osu['version']}]"
                    preview = osu["preview_ms"] / 1000.0 if osu["preview_ms"] > 0 else feat["preview"]
                else:
                    bpm, raw_times = onset_times(feat)
                    mode, preview = "audio onsets", feat["preview"]
                    grid0 = raw_times[0] if raw_times else 0.0
                if not osu:
                    # Fake an osu!-like object list from the onsets so the same recipes apply.
                    osu = {"objects": [(t * 1000.0, 256, 192, 1, t * 1000.0, 1) for t in raw_times]}
                orow = dict(zip([round(o[0] / 1000.0, 3) for o in osu["objects"]], object_rows(osu))) if "timing" in osu else {}
                for d_i, spec in enumerate(DIFFICULTIES):
                    name = spec[0]
                    events = build_events(osu, bpm, spec)
                    style = int(spec[6])
                    classes = None
                    if style == 0 and events:
                        # Quiet phrases breathe on the beat grid (Hard keeps offbeats).
                        _, e0 = hints_for(feat, [e[0] for e in events])
                        classes = phrase_classes([e[0] for e in events], e0, bpm, grid0)
                        events, classes = thin_quiet_phrases(events, classes, bpm, grid0,
                                                             0.5 if spec[1] <= 0.25 else 1.0)
                    times = [e[0] for e in events]
                    holds = [e[1] for e in events]
                    if len(times) < 24:
                        print(f"[generate_maps]   ({name}: only {len(times)} notes, skipped)")
                        continue
                    rows, energy = hints_for(feat, times)
                    if orow:  # blend the mapper's vertical placement with the spectrum
                        rows = [orow.get(round(t, 3), r) if (k % 3 == 0) else r for k, (t, r) in enumerate(zip(times, rows))]
                    positions = positions_for(spec, times, rows, energy, bpm, seed=n * 10 + d_i + 7,
                                              classes=classes, grid0=grid0)
                    data = build_map(title, artist, bpm, times, positions, feat["duration"], preview,
                                     spec[5], item.get("source"), version=name,
                                     creator=item.get("creator") or "Prism Auto-Mapper", set_key=set_key,
                                     holds=holds)
                    if item.get("license"):
                        data["license"] = item["license"]
                    for k in ("genre", "artist_unicode", "title_unicode", "song_source", "tags"):
                        if item.get(k):
                            data[k] = item[k]
                    dest = out / f"{set_key}_{name.lower()}"
                    dest.mkdir(parents=True, exist_ok=True)
                    if not written:
                        (dest / "audio.ogg").write_bytes(ogg.read_bytes())
                        (dest / "cover.jpg").write_bytes(cover_bytes(item, set_key))
                        data["cover"] = "cover.jpg"
                    else:  # difficulties share one audio file + cover to keep the APK small
                        data["audio"] = f"../{written[0].name}/audio.ogg"
                        data["cover"] = f"../{written[0].name}/cover.jpg"
                    written.append(dest)
                    (dest / "map.json").write_text(json.dumps(data, indent=1, ensure_ascii=False))
                    n_holds = sum(1 for h in holds if h > 0)
                    print(f"[generate_maps] OK  {dest.name}: {data['note_count']} notes ({n_holds} holds), "
                          f"{data['bpm']} BPM, {data['difficulty']} stars ({mode})")
                if not written:
                    raise ValueError("no difficulty had enough notes")
            made += 1
        except Exception as exc:  # one bad file must not break the build
            print(f"[generate_maps] SKIP {src.name}: {exc}", file=sys.stderr)
            for dest in written:
                for f in dest.glob("*"):
                    f.unlink(missing_ok=True)
                dest.rmdir()
    rows = write_index(out)
    print(f"[generate_maps] generated {made} song(s); {len(rows)} map(s) indexed in {out / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
