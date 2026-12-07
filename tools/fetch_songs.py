#!/usr/bin/env python3
"""Fetch fast rhythm-game songs for Prism. No login is needed.

Primary source: public osu! beatmap mirrors (NeriNyan, then Nekoha, then
catboy.best and osu.direct as extra fallbacks). Ranked and loved beatmap sets
that match the query are downloaded as .osz archives in memory. Only the audio
and the hardest standard .osu difficulty are kept. The .osu file carries the
exact Title, Artist, BPM and human-mapped timing that generate_maps.py uses.
Backgrounds, videos and the archive itself are never written to disk.

Fallback source: the Internet Archive advanced-search API. It only takes
openly licensed electronic, chiptune and netlabel audio, and checks the BPM
with librosa.

The output folder doubles as a cache. Its index.json remembers every set
already fetched, so later runs (and CI runs with actions/cache) reuse files
instead of downloading them again. manifest.json lists this run's selection
for generate_maps.py.

Examples:
  python tools/fetch_songs.py
  python tools/fetch_songs.py --query "nightcore,camellia,breakcore" --limit 15 --min-bpm 150
  python tools/fetch_songs.py --source archive --query chiptune

Only download music you have the right to use; keep such builds personal.
"""
from __future__ import annotations

import argparse
import io
import json
import sys
import time
import zipfile
from pathlib import Path
from urllib.parse import quote

import requests

sys.path.insert(0, str(Path(__file__).resolve().parent))
from osu_format import main_bpm, read_osz  # noqa: E402

UA = {"User-Agent": "prism-rhythm-fetcher/2.0 (+github actions)"}
MAX_AUDIO = 10 * 1024 * 1024        # skip tracks whose audio is over 10 MB
MAX_OSZ = 45 * 1024 * 1024          # archives are streamed into memory up to this size
MIN_LEN, MAX_LEN = 45, 420          # seconds


# --------------------------------------------------------------------------- helpers

def log(msg: str) -> None:
    print(f"[fetch_songs] {msg}", flush=True)


def get_json(url: str, params: dict | None = None, timeout: int = 20):
    try:
        r = requests.get(url, params=params, headers=UA, timeout=timeout)
    except requests.RequestException as exc:
        log(f"  ! {url} unreachable: {exc.__class__.__name__}")
        return None
    if r.status_code != 200:
        log(f"  ! {r.url} -> HTTP {r.status_code} {r.text[:120]!r}")
        return None
    try:
        return r.json()
    except ValueError:
        log(f"  ! {r.url} returned non-JSON: {r.text[:120]!r}")
        return None


def pick(d: dict, *keys, default=None):
    for k in keys:
        if isinstance(d, dict) and k in d and d[k] not in (None, ""):
            return d[k]
    return default


STATUS_OK = {"ranked", "loved", "approved", "1", "2", "4"}


def normalize_set(raw: dict) -> dict | None:
    """Map the different mirror response shapes onto one dict."""
    if not isinstance(raw, dict):
        return None
    sid = pick(raw, "id", "beatmapset_id", "SetID", "SetId", "set_id")
    if sid is None:
        return None
    maps = pick(raw, "beatmaps", "ChildrenBeatmaps", "children", default=[]) or []
    diffs = []
    for b in maps:
        if not isinstance(b, dict):
            continue
        mode = pick(b, "mode_int", "Mode", "mode", default=0)
        if isinstance(mode, str):
            mode = {"osu": 0, "taiko": 1, "fruits": 2, "mania": 3}.get(mode, 0 if mode.isdigit() is False else int(mode))
        diffs.append({
            "version": str(pick(b, "version", "DiffName", "Version", default="")),
            "stars": float(pick(b, "difficulty_rating", "DifficultyRating", "difficulty", "stars", default=0) or 0),
            "mode": int(mode or 0),
            "length": float(pick(b, "total_length", "TotalLength", "hit_length", "HitLength", default=0) or 0),
            "bpm": float(pick(b, "bpm", "BPM", default=0) or 0),
        })
    status = str(pick(raw, "status", "ranked", "RankedStatus", default="")).lower()
    bpm = float(pick(raw, "bpm", "BPM", default=0) or 0) or max((d["bpm"] for d in diffs), default=0)
    length = max((d["length"] for d in diffs), default=0) or float(pick(raw, "total_length", default=0) or 0)
    return {
        "set_id": int(sid),
        "title": str(pick(raw, "title", "Title", default="")),
        "artist": str(pick(raw, "artist", "Artist", default="")),
        "creator": str(pick(raw, "creator", "Creator", default="")),
        "status": status,
        "bpm": bpm,
        "length": length,
        "video": bool(pick(raw, "video", "HasVideo", default=False)),
        "diffs": diffs,
        "plays": int(pick(raw, "play_count", "playcount", "PlayCount", default=0) or 0),
    }


def unwrap_list(data) -> list:
    if isinstance(data, list):
        return data
    if isinstance(data, dict):
        for k in ("data", "beatmapsets", "results", "sets", "items"):
            if isinstance(data.get(k), list):
                return data[k]
    return []


# --------------------------------------------------------------------------- osu! mirrors

class Mirror:
    def __init__(self, name, search_url, params_fn, download_fns):
        self.name = name
        self.search_url = search_url
        self.params_fn = params_fn
        self.download_fns = download_fns
        self.failures = 0

    def search(self, query: str, amount: int, page: int) -> list[dict]:
        data = get_json(self.search_url, self.params_fn(query, amount, page))
        if data is None:
            self.failures += 1
            return []
        out = [s for s in (normalize_set(x) for x in unwrap_list(data)) if s]
        log(f"  {self.name}: {len(out)} set(s) for {query!r}")
        return out


MIRRORS = [
    Mirror("NeriNyan", "https://api.nerinyan.moe/search",
           lambda q, n, p: {"q": q, "s": "ranked,loved", "m": "0", "sort": "plays_desc", "ps": n, "p": p},
           [lambda i: f"https://api.nerinyan.moe/d/{i}?noVideo=true&noBg=true&noHitsound=true&noStoryboard=true"]),
    Mirror("Nekoha", "https://mirror.nekoha.moe/api/search",
           lambda q, n, p: {"q": q, "query": q, "status": "ranked,loved", "mode": 0, "sort": "plays_desc", "amount": n, "limit": n, "page": p},
           [lambda i: f"https://mirror.nekoha.moe/api/d/{i}?noVideo=1",
            lambda i: f"https://mirror.nekoha.moe/d/{i}"]),
    Mirror("catboy", "https://catboy.best/api/v2/search",
           lambda q, n, p: {"query": q, "status": 1, "mode": 0, "limit": n, "offset": p * n},
           [lambda i: f"https://catboy.best/d/{i}n"]),
    Mirror("osu.direct", "https://osu.direct/api/v2/search",
           lambda q, n, p: {"q": q, "query": q, "status": 1, "mode": 0, "amount": n, "offset": p * n},
           [lambda i: f"https://osu.direct/api/d/{i}?noVideo=1"]),
]


_DL_ORDER: list = []   # (mirror, url_fn) pairs; the last one that worked moves to the front


def download_osz(set_id: int, mirrors: list[Mirror]) -> bytes | None:
    if not _DL_ORDER:
        _DL_ORDER.extend((m, fn) for m in mirrors for fn in m.download_fns)
    for pair in list(_DL_ORDER):
        m, fn = pair
        try:
            with requests.get(fn(set_id), headers=UA, timeout=60, stream=True, allow_redirects=True) as r:
                if r.status_code != 200:
                    log(f"    {m.name} download HTTP {r.status_code}")
                    continue
                buf = io.BytesIO()
                for chunk in r.iter_content(128 * 1024):
                    buf.write(chunk)
                    if buf.tell() > MAX_OSZ:
                        raise ValueError("archive too large")
            data = buf.getvalue()
        except Exception as exc:  # network errors, size cap
            log(f"    {m.name} download failed: {exc}")
            continue
        if not data.startswith(b"PK"):
            log(f"    {m.name} returned a non-zip body ({data[:60]!r})")
            continue
        if _DL_ORDER[0] is not pair:
            _DL_ORDER.remove(pair)
            _DL_ORDER.insert(0, pair)
            log(f"    downloads now try {m.name} first")
        return data
    return None


def fetch_from_mirrors(tags, args, index, out_dir, manifest) -> None:
    seen = {e["set_id"] for e in manifest if "set_id" in e}
    pools: list[list[dict]] = []
    working = [m for m in MIRRORS]
    for tag in tags:
        found: list[dict] = []
        for m in working:
            for page in range(2):
                found += m.search(tag, 50, page)
            if found:
                break
        pools.append(found)
    # Round-robin through the tags for variety, most-played first.
    for pool in pools:
        pool.sort(key=lambda s: -s["plays"])
    order: list[dict] = []
    while any(pools):
        for pool in pools:
            if pool:
                order.append(pool.pop(0))

    for s in order:
        if len(manifest) >= args.limit:
            return
        sid = s["set_id"]
        if sid in seen:
            continue
        seen.add(sid)
        if s["status"] and s["status"] not in STATUS_OK:
            continue
        std = [d for d in s["diffs"] if d["mode"] == 0] or s["diffs"]
        if s["diffs"] and not std:
            continue
        if s["bpm"] and s["bpm"] < args.min_bpm:
            continue
        if s["length"] and not (MIN_LEN <= s["length"] <= MAX_LEN):
            continue
        key = f"osu_{sid}"
        if key in index and all((out_dir / index[key][f]).exists() for f in ("audio", "osu")):
            entry = dict(index[key])
            log(f"  = cached  {entry['artist']} - {entry['title']}")
        else:
            hardest = max(std, key=lambda d: d["stars"])["version"] if std else None
            data = download_osz(sid, working)
            if data is None:
                continue
            try:
                got = read_osz(data, hardest)
            except (ValueError, zipfile.BadZipFile) as exc:
                log(f"  - skip set {sid}: {exc}")
                continue
            finally:
                del data   # the .osz never touches the disk
            if len(got["audio_bytes"]) > MAX_AUDIO:
                log(f"  - skip set {sid}: audio {len(got['audio_bytes']) / 1e6:.1f} MB > 10 MB")
                continue
            osu = got["osu"]
            bpm, offset = main_bpm(osu)
            if bpm < args.min_bpm:
                log(f"  - skip set {sid}: {bpm:.0f} BPM < {args.min_bpm}")
                continue
            ext = Path(got["audio_name"]).suffix.lower() or ".mp3"
            (out_dir / f"{key}{ext}").write_bytes(got["audio_bytes"])
            (out_dir / f"{key}.osu").write_text(got["osu_raw"] or "", encoding="utf-8")
            entry = {
                "audio": f"{key}{ext}", "osu": f"{key}.osu", "set_id": sid,
                "artist": osu["artist"] or s["artist"], "title": osu["title"] or s["title"],
                "creator": osu["creator"] or s["creator"], "version": osu["version"],
                "bpm": bpm, "offset_ms": offset, "source": f"osu! beatmapset {sid}",
            }
            index[key] = entry
            log(f"  + {entry['artist']} - {entry['title']} [{entry['version']}] {bpm:.0f} BPM")
        manifest.append(entry)


# --------------------------------------------------------------------------- Internet Archive

ARCHIVE_SUBJECTS = '(subject:(chiptune OR electronic OR breakcore OR "drum and bass" OR nightcore OR "8-bit" OR techno OR trance) OR collection:(netlabels))'


def estimate_bpm(path: Path) -> float:
    try:
        import librosa
        import numpy as np

        y, sr = librosa.load(str(path), sr=22050, mono=True, duration=60)
        tempo, _ = librosa.beat.beat_track(y=y, sr=sr)
        return float(np.atleast_1d(tempo)[0])
    except Exception:
        return 0.0


def fetch_from_archive(tags, args, index, out_dir, manifest) -> None:
    text = " OR ".join(f'"{t}"' for t in tags)
    q = f"mediatype:(audio) AND {ARCHIVE_SUBJECTS}" + (f" AND ({text} OR {ARCHIVE_SUBJECTS})" if text else "")
    params = [("q", q), ("fl[]", "identifier"), ("fl[]", "title"), ("fl[]", "creator"),
              ("fl[]", "licenseurl"), ("sort[]", "downloads desc"), ("rows", "60"), ("page", "1"), ("output", "json")]
    data = get_json("https://archive.org/advancedsearch.php", params)
    docs = ((data or {}).get("response") or {}).get("docs", [])
    log(f"  archive.org: {len(docs)} item(s)")
    for doc in docs:
        if len(manifest) >= args.limit:
            return
        ident = doc.get("identifier")
        if not ident or not doc.get("licenseurl"):
            continue  # only openly licensed items
        key = f"ia_{ident}"[:80]
        if key in index and (out_dir / index[key]["audio"]).exists():
            manifest.append(dict(index[key]))
            continue
        meta = get_json(f"https://archive.org/metadata/{quote(ident)}")
        files = (meta or {}).get("files", [])
        cands = []
        for f in files:
            name = f.get("name", "")
            size = int(f.get("size") or 0)
            try:
                length = float(f.get("length") or 0)
            except ValueError:
                length = 0.0
            if name.lower().endswith((".mp3", ".ogg")) and 200_000 < size <= MAX_AUDIO and (not length or MIN_LEN <= length <= MAX_LEN):
                cands.append((size, name, f))
        if not cands:
            continue
        _, name, f = sorted(cands)[len(cands) // 2]
        ext = Path(name).suffix.lower()
        dest = out_dir / f"{key}{ext}"
        try:
            with requests.get(f"https://archive.org/download/{quote(ident)}/{quote(name)}", headers=UA, timeout=90, stream=True) as r:
                r.raise_for_status()
                with open(dest, "wb") as fh:
                    for chunk in r.iter_content(128 * 1024):
                        fh.write(chunk)
        except Exception as exc:
            log(f"  - skip {ident}: {exc}")
            dest.unlink(missing_ok=True)
            continue
        bpm = estimate_bpm(dest)
        if bpm and bpm < args.min_bpm and not (bpm < 95 and bpm * 2 >= args.min_bpm):
            log(f"  - skip {ident}: ~{bpm:.0f} BPM")
            dest.unlink(missing_ok=True)
            continue
        title = f.get("title") or Path(name).stem.replace("_", " ")
        creator = doc.get("creator")
        if isinstance(creator, list):
            creator = creator[0] if creator else ""
        entry = {"audio": dest.name, "artist": str(f.get("artist") or creator or "Unknown Artist")[:80],
                 "title": str(title)[:100], "creator": "Internet Archive",
                 "source": f"https://archive.org/details/{ident}", "license": doc.get("licenseurl")}
        index[key] = entry
        manifest.append(entry)
        log(f"  + {entry['artist']} - {entry['title']} (archive.org, ~{bpm:.0f} BPM)")


# --------------------------------------------------------------------------- main

def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--query", "-q", default="nightcore", help='comma-separated tags, e.g. "nightcore,camellia,breakcore"')
    ap.add_argument("--limit", "-n", type=int, default=15, help="max songs (default 15)")
    ap.add_argument("--min-bpm", type=float, default=140, help="skip slower songs (default 140)")
    ap.add_argument("--out", "-o", default="build/downloads", help="download + cache folder")
    ap.add_argument("--source", choices=["auto", "osu", "archive"], default="auto")
    args = ap.parse_args(argv)

    tags = [t.strip() for t in args.query.split(",") if t.strip()] or ["nightcore"]
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    index_path = out_dir / "index.json"
    try:
        index = json.loads(index_path.read_text()) if index_path.exists() else {}
    except (OSError, ValueError):
        index = {}
    manifest: list[dict] = []
    start = time.monotonic()

    if args.source in ("auto", "osu"):
        log(f"osu! mirrors: tags={tags} min_bpm={args.min_bpm} limit={args.limit}")
        fetch_from_mirrors(tags, args, index, out_dir, manifest)
    if args.source == "archive" or (args.source == "auto" and len(manifest) < args.limit):
        log(f"Internet Archive fallback ({len(manifest)}/{args.limit} so far)")
        fetch_from_archive(tags, args, index, out_dir, manifest)

    # Paths in the manifest are absolute-ish (relative to cwd) for generate_maps.py.
    out = []
    for e in manifest:
        e = dict(e)
        e["file"] = str(out_dir / e["audio"])
        if e.get("osu"):
            e["osu_file"] = str(out_dir / e["osu"])
        out.append(e)
    (out_dir / "manifest.json").write_text(json.dumps(out, indent=2, ensure_ascii=False))
    index_path.write_text(json.dumps(index, indent=2, ensure_ascii=False))
    log(f"selected {len(out)} song(s) in {time.monotonic() - start:.0f}s -> {out_dir / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
