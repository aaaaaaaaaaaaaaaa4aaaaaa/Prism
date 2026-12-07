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
    objects: list[tuple[float, int, int, int]] = []   # (time_ms, x, y, type)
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
            objects.append((t, x, y, typ))
    objects.sort()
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
    for _, _, y, _ in osu["objects"]:
        rows.append(2 - max(0, min(2, int(y / 128.0))))
    return rows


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
