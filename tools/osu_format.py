"""Minimal osu! (.osu / .osz) reader shared by fetch_songs.py and generate_maps.py.

Only what Prism needs: metadata, audio filename, timing points (exact BPM and
offset) and hit-object timestamps/positions.
"""
from __future__ import annotations

import io
import re
import zipfile

AUDIO_EXTS = (".mp3", ".ogg")
IMAGE_EXTS = (".jpg", ".jpeg", ".png")


def parse_osu(text: str) -> dict:
    section = ""
    general: dict[str, str] = {}
    meta: dict[str, str] = {}
    diff: dict[str, str] = {}
    timing: list[tuple[float, float, bool]] = []      # (time_ms, beat_length, uninherited)
    objects: list[tuple] = []   # (time_ms, x, y, type, end_ms, slides)
    background = ""
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("//"):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1]
            continue
        if section in ("General", "Metadata", "Difficulty"):
            if ":" in line:
                k, v = line.split(":", 1)
                {"General": general, "Metadata": meta, "Difficulty": diff}[section][k.strip()] = v.strip()
        elif section == "Events":
            # Background line: 0,0,"bg.jpg",0,0  (video lines start with "Video" or "1")
            parts = [p.strip() for p in line.split(",")]
            if not background and len(parts) >= 3 and parts[0] in ("0", "Background") and parts[1] == "0":
                background = parts[2].strip('"')
        elif section == "TimingPoints":
            parts = line.split(",")
            if len(parts) < 2:
                continue
            try:
                t = float(parts[0])
                bl = float(parts[1])
            except ValueError:
                continue
            unin = (parts[6].strip() == "1") if len(parts) > 6 else bl > 0
            timing.append((t, bl, unin and bl > 0))
        elif section == "HitObjects":
            parts = line.split(",")
            if len(parts) < 4:
                continue
            try:
                x, y, t, typ = int(float(parts[0])), int(float(parts[1])), float(parts[2]), int(parts[3])
            except ValueError:
                continue
            end, slides, length = t, 1, 0.0
            try:
                if typ & 2 and len(parts) >= 8:      # slider: curve, slides, pixel length
                    slides = max(1, int(parts[6]))
                    length = float(parts[7])
                elif typ & 8 and len(parts) >= 6:    # spinner: end time
                    end = float(parts[5])
            except ValueError:
                pass
            objects.append([t, x, y, typ, end, slides, length])
    objects.sort(key=lambda o: o[0])
    _slider_ends(objects, timing, float(diff.get("SliderMultiplier", "1.4") or 1.4))
    objects = [tuple(o[:6]) for o in objects]
    return {
        "audio": general.get("AudioFilename", ""),
        "mode": int(general.get("Mode", "0") or 0),
        "preview_ms": int(float(general.get("PreviewTime", "-1") or -1)),
        "title": meta.get("Title", "") or meta.get("TitleUnicode", ""),
        "artist": meta.get("Artist", "") or meta.get("ArtistUnicode", ""),
        "title_unicode": meta.get("TitleUnicode", ""),
        "artist_unicode": meta.get("ArtistUnicode", ""),
        "source": meta.get("Source", ""),
        "tags": meta.get("Tags", ""),
        "background": background,
        "creator": meta.get("Creator", ""),
        "version": meta.get("Version", ""),
        "set_id": meta.get("BeatmapSetID", ""),
        "od": float(diff.get("OverallDifficulty", "5") or 5),
        "timing": timing,
        "objects": objects,
    }


def _slider_ends(objects: list, timing: list, multiplier: float) -> None:
    """Fill end times of sliders: length / (multiplier * 100 * SV) * beatLength * slides."""
    red = [(t, bl) for t, bl, u in timing if u]
    green = [(t, bl) for t, bl, u in timing if not u and bl < 0]
    for o in objects:
        if not (o[3] & 2) or o[6] <= 0:
            continue
        t = o[0]
        bl = next((b for tt, b in reversed(red) if tt <= t + 1), red[0][1] if red else 500.0)
        sv_bl = next((b for tt, b in reversed(green) if tt <= t + 1), -100.0)
        sv = max(0.1, min(10.0, -100.0 / sv_bl)) if sv_bl < 0 else 1.0
        o[4] = t + o[6] / (multiplier * 100.0 * sv) * bl * o[5]


def main_bpm(osu: dict) -> tuple[float, float]:
    """Return (bpm, offset_ms) of the uninherited timing point that lasts longest."""
    red = [(t, bl) for t, bl, u in osu["timing"] if u]
    if not red:
        return 120.0, 0.0
    end = osu["objects"][-1][0] if osu["objects"] else red[-1][0] + 60000
    best_bl, best_dur, best_off = red[0][1], -1.0, red[0][0]
    for i, (t, bl) in enumerate(red):
        nxt = red[i + 1][0] if i + 1 < len(red) else max(end, t)
        dur = nxt - t
        if dur > best_dur:
            best_bl, best_dur, best_off = bl, dur, t
    return round(60000.0 / best_bl, 3), best_off


def object_rows(osu: dict) -> list[int]:
    """Row hint per object from the osu! playfield y (0..384, y grows downward)."""
    rows = []
    for o in osu["objects"]:
        y = o[2]
        rows.append(2 - max(0, min(2, int(y / 128.0))))
    return rows


# Difficulty recipes shared with game/scripts/map_builder.gd:
# (name, min gap in beats, min gap seconds, max notes/s, hold min beats (0 = no holds), approach ms,
#  style (0 normal, 1 tech: off-grid + slider rhythm, 2 insane: dense + jumps), hold min seconds)
DIFFICULTIES = [
    ("Easy", 1.0, 0.42, 3, 0.75, 950, 0, 0.35),
    ("Medium", 0.5, 0.22, 4, 0.75, 820, 0, 0.35),
    ("Hard", 0.25, 0.11, 8, 1.0, 700, 0, 0.4),
    ("Tech", 0.25, 0.10, 10, 1.5, 650, 1, 0.5),
    ("Insane", 0.125, 0.065, 14, 1.0, 520, 2, 0.4),
]
STYLE_NORMAL, STYLE_TECH, STYLE_INSANE = 0, 1, 2


def build_events(osu: dict, bpm: float, spec: tuple) -> list[tuple[float, float]]:
    """(time_s, hold_s) note events for one difficulty recipe.

    Normal recipes keep slider *heads* (long sliders become hold notes).
    Tech also adds slider repeats/ends, for denser, irregular, technical rhythm."""
    _, gap_beats, gap_s, nps, hold_beats, _, tech, hold_s = spec
    beat = 60.0 / max(bpm, 1.0)
    raw: list[tuple[float, float]] = []
    for o in osu["objects"]:
        t, typ, end, slides = o[0] / 1000.0, o[3], o[4] / 1000.0, o[5]
        dur = max(0.0, end - t)
        if typ & 8:  # spinner -> one hold at the centre-ish
            raw.append((t, min(dur, 3.0) if hold_beats else 0.0))
            continue
        if typ & 2 and hold_beats and dur >= max(beat * hold_beats, hold_s) and not (tech and slides > 1):
            raw.append((t, min(dur, 4.0)))
            continue
        raw.append((t, 0.0))
        if tech and typ & 2 and dur > 0:
            span = dur / max(slides, 1)
            for k in range(1, slides + 1):
                raw.append((t + span * k, 0.0))
    raw.sort()
    out: list[tuple[float, float]] = []
    busy_until = 0.0
    min_gap = max(beat * gap_beats, gap_s)
    for t, h in raw:
        if t < 0.6 or t < busy_until:
            continue
        if out and t - out[-1][0] < min_gap:
            continue
        recent = sum(1 for c, _ in out[-nps:] if t - c < 1.0)
        if recent >= nps:
            continue
        out.append((t, round(h, 3)))
        busy_until = t + h + (min_gap if h > 0 else 0.0)
    return add_sustain_holds(out, beat, tech, min_gap)


def add_sustain_holds(events: list[tuple[float, float]], beat: float, tech: bool,
                      min_gap: float = 0.0) -> list[tuple[float, float]]:
    """A note followed by a long pause becomes a hold that lasts until 0.75 beat
    before the next note (held vocals, synth swells, breakdowns). The pause must
    be at least 1.5 beats and 2.5x the difficulty's own note spacing, so sparse
    Easy maps do not turn into hold-only maps."""
    if tech:
        return events
    out = list(events)
    for i in range(len(out) - 1):
        t, h = out[i]
        if h > 0:
            continue
        gap = out[i + 1][0] - t
        if gap >= max(beat * 1.5, min_gap * 2.5):
            out[i] = (t, round(min(gap - beat * 0.75, 2.5), 3))
    return out


def thin_times(times: list[float], min_gap: float, max_nps: int = 8, start: float = 0.5) -> list[float]:
    """Keep the human rhythm but drop notes closer than min_gap (seconds)."""
    out: list[float] = []
    for t in sorted(times):
        if t < start:
            continue
        if out and t - out[-1] < min_gap:
            continue
        recent = 0
        for c in reversed(out):
            if t - c >= 1.0:
                break
            recent += 1
        if recent >= max_nps:
            continue
        out.append(t)
    return out


def read_osz(data: bytes, prefer_version: str | None = None) -> dict:
    """Pick the hardest standard difficulty and return {'osu': parsed, 'audio_name', 'audio_bytes'}."""
    zf = zipfile.ZipFile(io.BytesIO(data))
    names = zf.namelist()
    diffs = []
    for n in names:
        if n.lower().endswith(".osu"):
            try:
                parsed = parse_osu(zf.read(n).decode("utf-8", errors="replace"))
            except Exception:
                continue
            if parsed["objects"]:
                diffs.append(parsed)
    if not diffs:
        raise ValueError("no playable .osu difficulty inside archive")
    std = [d for d in diffs if d["mode"] == 0] or diffs
    chosen = None
    if prefer_version:
        chosen = next((d for d in std if d["version"].strip().lower() == prefer_version.strip().lower()), None)
    if chosen is None:
        chosen = max(std, key=lambda d: (len(d["objects"]) / max(1.0, (d["objects"][-1][0] - d["objects"][0][0]) / 1000.0)) * (1 + d["od"] / 10.0))
    audio_name = chosen["audio"]
    lookup = {n.lower(): n for n in names}
    real = lookup.get(audio_name.lower()) or lookup.get(audio_name.replace("\\", "/").lower())
    if real is None:
        cands = [n for n in names if n.lower().endswith(AUDIO_EXTS)]
        if not cands:
            raise ValueError("no audio file inside archive")
        real = max(cands, key=lambda n: zf.getinfo(n).file_size)
    # Cover art: the difficulty's [Events] background, else the largest image in the archive.
    cover_name = None
    bg = chosen.get("background", "")
    if bg:
        cover_name = lookup.get(bg.lower()) or lookup.get(bg.replace("\\", "/").lower())
    if cover_name is None:
        imgs = [n for n in names if n.lower().endswith(IMAGE_EXTS)]
        if imgs:
            cover_name = max(imgs, key=lambda n: zf.getinfo(n).file_size)
    return {"osu": chosen, "audio_name": real, "audio_bytes": zf.read(real),
            "osu_raw": _raw_for(zf, names, chosen),
            "cover_name": cover_name, "cover_bytes": zf.read(cover_name) if cover_name else None}


def _raw_for(zf: zipfile.ZipFile, names: list[str], chosen: dict) -> str:
    for n in names:
        if n.lower().endswith(".osu"):
            txt = zf.read(n).decode("utf-8", errors="replace")
            if re.search(r"^Version:\s*" + re.escape(chosen["version"]) + r"\s*$", txt, re.M):
                return txt
    return ""
