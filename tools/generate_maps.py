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

Output: <out>/<slug>/map.json + <out>/<slug>/audio.ogg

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

AUDIO_EXTS = {".mp3", ".ogg", ".wav", ".flac", ".m4a", ".opus"}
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
    raw = 0.55 * nps + 0.2 * peak + 0.25 * speed
    star = 1.0 + 9.0 * (1.0 - math.exp(-raw / 8.0))
    return round(max(1.0, min(10.0, star)), 1)


def build_map(title: str, artist: str, bpm: float, times: list[float],
              positions: list[tuple[int, int]], duration_s: float,
              preview_s: float | None = None, approach_ms: int = 750,
              source: str | None = None) -> dict:
    notes = [{"time_ms": int(round(t * 1000)), "x": int(p[0]), "y": int(p[1])}
             for t, p in zip(times, positions)]
    data = {
        "title": title,
        "artist": artist,
        "bpm": round(float(bpm), 2),
        "offset_ms": 0,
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

def analyse(wav_path: Path, seed: int) -> dict:
    import librosa
    import numpy as np

    y, sr = librosa.load(str(wav_path), sr=ANALYSIS_SR, mono=True)
    duration = len(y) / sr
    if duration < 20:
        raise ValueError(f"track too short ({duration:.1f}s)")

    y_h, y_p = librosa.effects.hpss(y)
    env_p = librosa.onset.onset_strength(y=y_p, sr=sr, hop_length=HOP)
    env_h = librosa.onset.onset_strength(y=y_h, sr=sr, hop_length=HOP)
    tempo, beat_frames = librosa.beat.beat_track(onset_envelope=env_p, sr=sr, hop_length=HOP)
    bpm = float(np.atleast_1d(tempo)[0]) if np.size(tempo) else 120.0
    if not (60 <= bpm <= 220):
        bpm = 120.0
    # Prefer the "fast" interpretation for rhythm-game feel (nightcore is fast).
    while bpm < 90:
        bpm *= 2
    beat_times = librosa.frames_to_time(beat_frames, sr=sr, hop_length=HOP)
    period = 60.0 / bpm

    # 1/4-beat snapping grid built from the detected beats.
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
    on_p = librosa.onset.onset_detect(onset_envelope=env_p, sr=sr, hop_length=HOP, units="frames")
    on_h = librosa.onset.onset_detect(onset_envelope=env_h, sr=sr, hop_length=HOP, units="frames")

    centroid = librosa.feature.spectral_centroid(y=y, sr=sr, hop_length=HOP)[0]
    rms = librosa.feature.rms(y=y, hop_length=HOP)[0]
    win = max(1, int(2.0 * sr / HOP))
    rms_s = np.convolve(rms, np.ones(win) / win, mode="same")
    lo, hi = np.percentile(rms_s, 10), np.percentile(rms_s, 95)
    energy = np.clip((rms_s - lo) / max(hi - lo, 1e-9), 0, 1)

    nframes = len(rms)

    def fr(t):
        return int(min(max(t * sr / HOP, 0), nframes - 1))

    # Candidates: (time, strength, source)
    cands = []
    for f in on_p:
        cands.append((librosa.frames_to_time(f, sr=sr, hop_length=HOP), float(env_pn[min(f, len(env_pn) - 1)]) * 1.0))
    for f in on_h:
        cands.append((librosa.frames_to_time(f, sr=sr, hop_length=HOP), float(env_hn[min(f, len(env_hn) - 1)]) * 0.85))
    for bt in beat_times:
        f = fr(bt)
        cands.append((float(bt), 0.45 + 0.4 * float(env_pn[min(f, len(env_pn) - 1)])))

    snapped = {}
    for t, s in cands:
        i = int(np.argmin(np.abs(grid - t)))
        if abs(grid[i] - t) <= 0.07:
            t = float(grid[i])
        key = round(t, 3)
        snapped[key] = max(snapped.get(key, 0.0), s)

    # Greedy density control: strongest onsets first, min gap depends on energy.
    chosen: list[float] = []
    min_strength = 0.18
    for t, s in sorted(snapped.items(), key=lambda kv: -kv[1]):
        if s < min_strength or t < 0.8 or t > duration - 0.5:
            continue
        e = float(energy[fr(t)])
        if e > 0.75:
            gap = max(period / 4, 0.11)
        elif e > 0.45:
            gap = max(period / 2, 0.16)
        elif e > 0.15:
            gap = max(period, 0.28)
        else:
            gap = max(period * 2, 0.5)
        # Weak onsets in loud parts must clear a higher bar.
        if s < 0.35 and e < 0.3:
            continue
        if any(abs(t - c) < gap for c in chosen):
            continue
        chosen.append(t)
    chosen.sort()

    # Hard cap ~8 notes per second in any 1 s window.
    capped: list[float] = []
    for t in chosen:
        recent = [c for c in capped if t - c < 1.0]
        if len(recent) < 8:
            capped.append(t)
    times = capped

    # Rows from spectral centroid (relative to this song).
    cvals = np.array([centroid[fr(t)] for t in times]) if times else np.array([0.0])
    q1, q2 = np.percentile(cvals, [33, 66])
    y_hints = []
    for t in times:
        c = centroid[fr(t)]
        y_hints.append(0 if c <= q1 else (1 if c <= q2 else 2))
    e_list = [float(energy[fr(t)]) for t in times]

    positions = assign_positions(times, y_hints, e_list, bpm, seed=seed)
    preview_frame = int(np.argmax(rms_s[: max(1, int(nframes * 0.8))]))
    preview = max(0.0, librosa.frames_to_time(preview_frame, sr=sr, hop_length=HOP) - 4.0)
    return {
        "bpm": bpm,
        "times": times,
        "positions": positions,
        "duration": duration,
        "preview": float(preview),
    }


# --------------------------------------------------------------------------- main

def convert_audio(src: Path, ogg_out: Path, wav_out: Path) -> float:
    from pydub import AudioSegment

    seg = AudioSegment.from_file(str(src))
    seg = seg.set_frame_rate(44100)
    if seg.channels > 2:
        seg = seg.set_channels(2)
    seg.export(str(ogg_out), format="ogg", codec="libvorbis", bitrate="96k")
    seg.set_channels(1).set_frame_rate(ANALYSIS_SR).export(str(wav_out), format="wav")
    return len(seg) / 1000.0


def read_tags(path: Path) -> tuple[str | None, str | None]:
    try:
        import mutagen

        f = mutagen.File(str(path), easy=True)
        if f is None or not f.tags:
            return None, None
        artist = (f.tags.get("artist") or [None])[0]
        title = (f.tags.get("title") or [None])[0]
        return artist, title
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
    return [{"file": str(p)} for p in sorted(inp.rglob("*")) if p.suffix.lower() in AUDIO_EXTS]


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--input", "-i", default="build/downloads", help="audio file or folder (with optional manifest.json)")
    ap.add_argument("--output", "-o", default="game/beatmaps", help="beatmap output root")
    ap.add_argument("--approach", type=int, default=750, help="approach_time_ms written to each map")
    ap.add_argument("--max-songs", type=int, default=50)
    args = ap.parse_args(argv)

    inp, out = Path(args.input), Path(args.output)
    out.mkdir(parents=True, exist_ok=True)
    items = collect_inputs(inp) if inp.exists() else []
    if not items:
        print(f"[generate_maps] no audio found in {inp}; nothing to do (starter_track still ships).")
        return 0

    made = 0
    for n, item in enumerate(items[: args.max_songs]):
        src = Path(item["file"])
        artist, title = item.get("artist"), item.get("title")
        if not (artist and title):
            ta, tt = read_tags(src)
            pa, pt = parse_artist_title(src.stem)
            artist = artist or ta or pa
            title = title or tt or pt
        slug = slugify(f"{artist}_{title}", fallback=f"track_{n}")
        if slug == "starter_track":
            slug += "_2"
        dest = out / slug
        try:
            dest.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory() as td:
                wav = Path(td) / "analysis.wav"
                convert_audio(src, dest / "audio.ogg", wav)
                res = analyse(wav, seed=n + 7)
            if len(res["times"]) < 30:
                raise ValueError(f"only {len(res['times'])} notes detected")
            data = build_map(title, artist, res["bpm"], res["times"], res["positions"],
                             res["duration"], res["preview"], args.approach, item.get("source"))
            (dest / "map.json").write_text(json.dumps(data, indent=2, ensure_ascii=False))
            made += 1
            print(f"[generate_maps] OK  {slug}: {data['note_count']} notes, {data['bpm']} BPM, {data['difficulty']}★")
        except Exception as exc:  # keep going: one bad file must not break the build
            print(f"[generate_maps] SKIP {src.name}: {exc}", file=sys.stderr)
            for f in ("audio.ogg", "map.json"):
                try:
                    (dest / f).unlink()
                except OSError:
                    pass
            try:
                dest.rmdir()
            except OSError:
                pass
    print(f"[generate_maps] generated {made} beatmap(s) into {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
