#!/usr/bin/env python3
"""Fetch fast rhythm-game songs for Prism. No login is needed.

Primary source: public osu! beatmap mirrors (NeriNyan, then Nekoha, then
catboy.best and osu.direct as extra fallbacks). Ranked and loved beatmap sets
for each genre (Nightcore, Camellia, Breakcore, Speedcore, DnB, Hardstyle,
Frenchcore, Anime Openings, Vocaloid, Touhou Remix, J-Core, Chiptune,
Electronic, Dubstep) are downloaded as .osz archives in memory, cycling across
genres so a pack stays balanced. Only the audio, the hardest standard .osu
difficulty (exact Title/Unicode titles, Artist, mapper, Source, Tags, BPM and
human-mapped timing) and the [Events] background (resized to a 512 px JPEG
cover) are kept. Videos and the archive itself are never written to disk.

Fallback source: the Internet Archive advanced-search API. It only takes
openly licensed electronic, chiptune and netlabel audio, and checks the BPM
with librosa.

The output folder doubles as a cache. Its index.json remembers every set
already fetched, so later runs (and CI runs with actions/cache) reuse files
instead of downloading them again. manifest.json lists this run's selection
for generate_maps.py.

Examples:
  python tools/fetch_songs.py
  python tools/fetch_songs.py --genres "nightcore,camellia,breakcore,dnb" --limit 30 --min-bpm 150
  python tools/fetch_songs.py --query "kobaryo" --genres "j-core" --max-bpm 260
  python tools/fetch_songs.py --source archive --query chiptune

Only download music you have the right to use; keep such builds personal.
"""
from __future__ import annotations

import argparse
import io
import json
import re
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
        if self.failures >= 2:   # mirror looks down; stop asking it
            return []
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


GENRES = {  # display name -> osu! mirror search text
    "Nightcore": "nightcore",
    "Camellia": "camellia",
    "Breakcore": "breakcore",
    "Speedcore": "speedcore",
    "DnB": "drum and bass",
    "Hardstyle": "hardstyle",
    "Frenchcore": "frenchcore",
    "Anime Openings": "tv size",
    "Vocaloid": "vocaloid",
    "Touhou Remix": "touhou",
    "J-Core": "j-core",
    "Chiptune": "chiptune",
    "Electronic": "electronic",
    "Dubstep": "dubstep",
}
MAX_PER_MAPPER = 2   # keeps one prolific mapper (or one song series) from filling the pack

# Extra search phrasings per genre, used to reach a large catalog (mirrors return ~100 per query).
CATALOG_QUERIES = {
    "Nightcore": ["nightcore", "nightcore cut ver", "sped up"],
    "Camellia": ["camellia", "camellia remix", "cametek"],
    "Breakcore": ["breakcore", "goreshit", "machine girl"],
    "Speedcore": ["speedcore", "extratone", "xi"],
    "DnB": ["drum and bass", "liquid dnb", "neurofunk"],
    "Hardstyle": ["hardstyle", "rawstyle", "hardcore"],
    "Frenchcore": ["frenchcore", "dr. peacock", "sefa"],
    "Anime Openings": ["tv size", "opening", "anime"],
    "Vocaloid": ["vocaloid", "hatsune miku", "kagamine"],
    "Touhou Remix": ["touhou", "iosys", "bad apple"],
    "J-Core": ["j-core", "dj noriken", "t+pazolite"],
    "Chiptune": ["chiptune", "8bit", "nanahira"],
    "Electronic": ["electronic", "future bass", "electro house"],
    "Dubstep": ["dubstep", "riddim", "virtual riot"],
}


def build_catalog(genres, args, size: int) -> list[dict]:
    """Metadata-only catalog (no downloads) of ~size sets, balanced across genres.
    The app's Online Hub 'Library' tab lists it and downloads songs on demand."""
    pools: list[tuple[str, list[dict]]] = []
    for name, query in genres:
        found: list[dict] = []
        seen_local: set[int] = set()
        for q in CATALOG_QUERIES.get(name, [query]):
            for m in MIRRORS:
                got = m.search(q, 100, 0)
                if got:
                    for s_ in got:
                        if s_["set_id"] not in seen_local:
                            seen_local.add(s_["set_id"])
                            found.append(s_)
                    break
        found.sort(key=lambda s_: -s_["plays"])
        pools.append((name, found))
        log(f"  catalog: {name}: {len(found)} candidate set(s)")
    out: list[dict] = []
    seen: set[int] = set()
    per_mapper: dict[str, int] = {}
    while len(out) < size and any(p for _, p in pools):
        for name, pool in pools:
            while pool:
                s_ = pool.pop(0)
                if s_["set_id"] in seen:
                    continue
                if s_["status"] and s_["status"] not in STATUS_OK:
                    continue
                std = [d for d in s_["diffs"] if d["mode"] == 0]
                if s_["diffs"] and not std:
                    continue
                if not s_["bpm"] or not (args.min_bpm <= s_["bpm"] <= args.max_bpm):
                    continue
                if s_["length"] and not (MIN_LEN <= s_["length"] <= MAX_LEN):
                    continue
                mapper = s_["creator"].lower()
                if per_mapper.get(mapper, 0) >= 4:
                    continue
                per_mapper[mapper] = per_mapper.get(mapper, 0) + 1
                seen.add(s_["set_id"])
                out.append({"id": s_["set_id"], "t": s_["title"][:90], "a": s_["artist"][:60],
                            "c": s_["creator"][:30], "bpm": round(s_["bpm"], 1), "len": int(s_["length"]),
                            "st": round(max((d["stars"] for d in std), default=0.0), 2), "g": name,
                            "p": s_["plays"], "s": s_["status"][:8]})
                break
            if len(out) >= size:
                break
    return out





# Search terms for the "Popular" list: an empty query sorted by plays gives the
# global top sets on mirrors that allow it; the famous titles below make sure the
# rhythm-game classics are found even where an empty query is refused.
POPULAR_QUERIES = [
    "", "freedom dive", "blue zenith", "harumachi clover", "night of knights", "bad apple",
    "teo", "sidetracked day", "image material", "the big black", "highscore", "brain power",
    "senbonzakura", "galaxy collapse", "ghost camellia", "padoru", "monochrome butterfly",
    "granat", "yomi yori kikoyu", "haitai", "kimi no bouken", "remote control", "everything will freeze",
    "airman", "chika chika", "gurenge", "unravel", "idol yoasobi", "racing into the night",
    "tsukinami", "hidamari no uta", "louder than steel", "rainbow tylenol", "save me", "xnor xnor xnor",
    "duca", "toby fox", "megalovania", "nanahira", "kanaria", "lisa", "linked horizon", "aitsuki nakuru",
    "cyberpunk", "koigokoro", "anima", "cirno", "the quick brown fox", "will stetson", "sotarks",
]


def _song_key(s_: dict) -> str:
    """Same song from different mappers -> one entry (keep the most played set)."""
    t = re.sub(r"\(.*?\)|\[.*?\]|tv size|cut ver\.?|sped up|nightcore", "", s_["title"].lower())
    artist = re.split(r"\s+(?:feat\.?|ft\.?|featuring|vs\.?|x)\s+|\s*[&,]\s*", s_["artist"].lower())[0]
    return re.sub(r"[^a-z0-9]+", "", artist) + "|" + re.sub(r"[^a-z0-9]+", "", t)


# Famous extreme maps (the "KOCMOC"-tier): searched by name for the Extreme tab.
EXTREME_QUERIES = [
    "kocmoc", "galaxy collapse", "the big black", "freedom dive", "blue zenith", "ascension to heaven",
    "imprinting", "aleph-0", "world's end valentine", "image material", "conflict siromaru",
    "rainbow dash likes girls", "save me", "xevel", "teo", "padoru", "sidetracked day", "notitle",
    "crystallized", "ghost camellia", "exit this earth's atomosphere", "parousia", "spin eternally",
    "glory days", "rejection", "chippy", "cirno's perfect math class", "airman", "neuro-fury",
    "the empress", "bang riot", "fiery hell", "time freeze", "night of nights", "hyperspace",
    "sendan life", "harumachi clover", "everything will freeze", "kami no kotoba", "yomi yori",
    "", "camellia", "xi", "dj sharpnel", "kobaryo", "laur", "sharks", "t+pazolite", "lite show magic",
]


def build_popular(size: int, queries: list[str] | None = None, min_stars: float = 0.0,
                  label: str = "popular", genre: str = "Popular") -> list[dict]:
    """The ~size most-played ranked/loved standard osu! songs, one set per song.
    With min_stars, only sets whose hardest standard difficulty reaches it."""
    found: dict[int, dict] = {}
    for q in (queries or POPULAR_QUERIES):
        pages = range(4) if q == "" else range(1)
        for page in pages:
            got = []
            for m in MIRRORS:
                got = m.search(q, 100, page)
                if got:
                    break
            for s_ in got or []:
                found.setdefault(s_["set_id"], s_)
            if not got:
                break
    log(f"  {label}: {len(found)} candidate set(s)")
    best: dict[str, dict] = {}
    for s_ in sorted(found.values(), key=lambda x: -x["plays"]):
        if s_["status"] and s_["status"] not in STATUS_OK:
            continue
        std = [d for d in s_["diffs"] if d["mode"] == 0]
        if s_["diffs"] and not std:
            continue
        if s_["length"] and not (MIN_LEN <= s_["length"] <= MAX_LEN):
            continue
        if not s_["bpm"]:
            continue
        if min_stars and max((d["stars"] for d in std), default=0.0) < min_stars:
            continue
        best.setdefault(_song_key(s_), s_)
    out = []
    for rank, s_ in enumerate(sorted(best.values(), key=lambda x: -x["plays"])[:size], 1):
        std = [d for d in s_["diffs"] if d["mode"] == 0]
        out.append({"id": s_["set_id"], "t": s_["title"][:90], "a": s_["artist"][:60],
                    "c": s_["creator"][:30], "bpm": round(s_["bpm"], 1), "len": int(s_["length"]),
                    "st": round(max((d["stars"] for d in std), default=0.0), 2), "g": genre,
                    "p": s_["plays"], "s": s_["status"][:8], "r": rank})
    return out


def save_cover(raw: bytes | None, dest: Path) -> bool:
    if not raw:
        return False
    try:
        from covers import optimize_cover
    except ImportError:
        return False
    jpg = optimize_cover(raw)
    if not jpg:
        return False
    dest.write_bytes(jpg)
    return True


def fetch_from_mirrors(genres, args, index, out_dir, manifest) -> None:
    """genres: list of (name, query). Cycles across genres, most-played first."""
    seen = {e["set_id"] for e in manifest if "set_id" in e}
    pools: list[tuple[str, list[dict]]] = []
    for name, query in genres:
        found: list[dict] = []
        for m in MIRRORS:
            for page in range(2):
                found += m.search(query, 50, page)
            if found:
                break
        found.sort(key=lambda s: -s["plays"])
        pools.append((name, found))
    order: list[tuple[str, dict]] = []
    while any(p for _, p in pools):
        for name, pool in pools:
            if pool:
                order.append((name, pool.pop(0)))

    per_mapper: dict[str, int] = {}
    for genre, s in order:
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
        if s["bpm"] and not (args.min_bpm <= s["bpm"] <= args.max_bpm):
            continue
        if s["length"] and not (MIN_LEN <= s["length"] <= MAX_LEN):
            continue
        mapper = s["creator"].lower()
        if per_mapper.get(mapper, 0) >= MAX_PER_MAPPER:
            continue
        key = f"osu_{sid}"
        if key in index and all((out_dir / index[key][f]).exists() for f in ("audio", "osu")):
            entry = dict(index[key])
            log(f"  = cached  [{genre}] {entry['artist']} - {entry['title']}")
        else:
            hardest = max(std, key=lambda d: d["stars"])["version"] if std else None
            data = download_osz(sid, MIRRORS)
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
            if not (args.min_bpm <= bpm <= args.max_bpm):
                log(f"  - skip set {sid}: {bpm:.0f} BPM outside {args.min_bpm:.0f}-{args.max_bpm:.0f}")
                continue
            ext = Path(got["audio_name"]).suffix.lower() or ".mp3"
            (out_dir / f"{key}{ext}").write_bytes(got["audio_bytes"])
            (out_dir / f"{key}.osu").write_text(got["osu_raw"] or "", encoding="utf-8")
            has_cover = save_cover(got.get("cover_bytes"), out_dir / f"{key}.jpg")
            entry = {
                "audio": f"{key}{ext}", "osu": f"{key}.osu", "set_id": sid, "genre": genre,
                "artist": osu["artist"] or s["artist"], "title": osu["title"] or s["title"],
                "artist_unicode": osu.get("artist_unicode", ""), "title_unicode": osu.get("title_unicode", ""),
                "creator": osu["creator"] or s["creator"], "version": osu["version"],
                "song_source": osu.get("source", ""), "tags": osu.get("tags", "")[:300],
                "bpm": bpm, "offset_ms": offset, "source": f"osu! beatmapset {sid}",
            }
            if has_cover:
                entry["cover"] = f"{key}.jpg"
            index[key] = entry
            log(f"  + [{genre}] {entry['artist']} - {entry['title']} [{entry['version']}] {bpm:.0f} BPM"
                f"{' + cover' if has_cover else ''}")
        per_mapper[mapper] = per_mapper.get(mapper, 0) + 1
        entry.setdefault("genre", genre)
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


def fetch_from_archive(genres, args, index, out_dir, manifest) -> None:
    text = " OR ".join(f'"{q}"' for _, q in genres)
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
        if bpm and bpm < 95 and bpm * 2 <= args.max_bpm:
            bpm *= 2
        if bpm and not (args.min_bpm <= bpm <= args.max_bpm):
            log(f"  - skip {ident}: ~{bpm:.0f} BPM")
            dest.unlink(missing_ok=True)
            continue
        title = f.get("title") or Path(name).stem.replace("_", " ")
        creator = doc.get("creator")
        if isinstance(creator, list):
            creator = creator[0] if creator else ""
        entry = {"audio": dest.name, "artist": str(f.get("artist") or creator or "Unknown Artist")[:80],
                 "title": str(title)[:100], "creator": "Internet Archive",
                 "source": f"https://archive.org/details/{ident}", "license": doc.get("licenseurl"),
                 "genre": "Open Electronic"}
        try:  # item thumbnail as cover art
            r = requests.get(f"https://archive.org/services/img/{quote(ident)}", headers=UA, timeout=30)
            if r.status_code == 200 and save_cover(r.content, out_dir / f"{key}.jpg"):
                entry["cover"] = f"{key}.jpg"
        except requests.RequestException:
            pass
        index[key] = entry
        manifest.append(entry)
        log(f"  + {entry['artist']} - {entry['title']} (archive.org, ~{bpm:.0f} BPM)")


# --------------------------------------------------------------------------- main

def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--genres", "-g", default=",".join(GENRES),
                    help="comma-separated genres to cycle through (default: all of %s)" % ", ".join(GENRES))
    ap.add_argument("--query", "-q", default="", help="extra comma-separated search terms, mixed in with the genres")
    ap.add_argument("--limit", "-n", type=int, default=30, help="max songs (default 30)")
    ap.add_argument("--min-bpm", type=float, default=140, help="skip slower songs (default 140)")
    ap.add_argument("--max-bpm", type=float, default=300, help="skip faster songs (default 300)")
    ap.add_argument("--out", "-o", default="build/downloads", help="download + cache folder")
    ap.add_argument("--source", choices=["auto", "osu", "archive"], default="auto")
    ap.add_argument("--catalog", type=int, default=0, help="also build a metadata catalog of ~N songs (no downloads)")
    ap.add_argument("--catalog-out", default="game/data/catalog.json")
    ap.add_argument("--popular", type=int, default=0, help="with --catalog: also list the N most-played songs")
    ap.add_argument("--extreme", type=int, default=0, help="with --catalog: also list N famous extreme (6+ star) maps")
    args = ap.parse_args(argv)

    lookup = {k.lower(): (k, v) for k, v in GENRES.items()}
    genres: list[tuple[str, str]] = []
    for q in [t.strip() for t in args.query.split(",") if t.strip()]:
        genres.append(lookup.get(q.lower(), (q.title(), q)))
    for g in [t.strip() for t in args.genres.split(",") if t.strip()]:
        item = lookup.get(g.lower(), (g.title(), g.lower()))
        if item not in genres:
            genres.append(item)
    if not genres:
        genres = [("Nightcore", "nightcore")]
    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)
    index_path = out_dir / "index.json"
    try:
        index = json.loads(index_path.read_text()) if index_path.exists() else {}
    except (OSError, ValueError):
        index = {}
    manifest: list[dict] = []
    start = time.monotonic()

    if args.catalog > 0:
        cat = build_catalog(genres, args, args.catalog)
        Path(args.catalog_out).parent.mkdir(parents=True, exist_ok=True)
        pop = build_popular(args.popular) if args.popular > 0 else []
        ext = build_popular(args.extreme, EXTREME_QUERIES, 6.0, "extreme", "Extreme") if args.extreme > 0 else []
        log(f"extreme: {len(ext)} song(s)" + (f", #1 {ext[0]['a']} - {ext[0]['t']} ({ext[0]['st']} stars)" if ext else ""))
        log(f"popular: {len(pop)} song(s)" + (f", #1 {pop[0]['a']} - {pop[0]['t']} ({pop[0]['p']} plays)" if pop else ""))
        Path(args.catalog_out).write_text(json.dumps({"version": 3, "songs": cat, "popular": pop, "extreme": ext},
                                                     ensure_ascii=False, separators=(",", ":")))
        log(f"catalog: {len(cat)} song(s) -> {args.catalog_out}")
        if args.limit <= 0:
            return 0

    if args.source in ("auto", "osu"):
        log(f"osu! mirrors: genres={[g for g, _ in genres]} bpm={args.min_bpm:.0f}-{args.max_bpm:.0f} limit={args.limit}")
        fetch_from_mirrors(genres, args, index, out_dir, manifest)
    if args.source == "archive" or (args.source == "auto" and len(manifest) < args.limit):
        log(f"Internet Archive fallback ({len(manifest)}/{args.limit} so far)")
        fetch_from_archive(genres, args, index, out_dir, manifest)

    # Paths in the manifest are absolute-ish (relative to cwd) for generate_maps.py.
    out = []
    for e in manifest:
        e = dict(e)
        e["file"] = str(out_dir / e["audio"])
        if e.get("osu"):
            e["osu_file"] = str(out_dir / e["osu"])
        if e.get("cover") and (out_dir / e["cover"]).exists():
            e["cover_file"] = str(out_dir / e["cover"])
        out.append(e)
    (out_dir / "manifest.json").write_text(json.dumps(out, indent=2, ensure_ascii=False))
    index_path.write_text(json.dumps(index, indent=2, ensure_ascii=False))
    log(f"selected {len(out)} song(s) in {time.monotonic() - start:.0f}s -> {out_dir / 'manifest.json'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
