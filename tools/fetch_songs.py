#!/usr/bin/env python3
"""Fetch Nightcore / electronic tracks from public GitHub repositories.

Uses the GitHub REST API (set GITHUB_TOKEN to avoid the 60 req/h anonymous
limit) to search repositories, walk their file trees and download .mp3/.ogg
files. Files over --max-mb (default 12 MB), Git LFS pointers, and anything
mutagen cannot decode are skipped so the APK stays small.

Writes the audio plus a manifest.json (file, artist, title, source) to --out,
which tools/generate_maps.py consumes.

Examples:
  python tools/fetch_songs.py                                   # default queries
  python tools/fetch_songs.py --query "nightcore" --limit 8
  python tools/fetch_songs.py --repo someone/their-music-repo --limit 5

Only download music you have the right to use. Many repos host copyrighted
audio; prefer repositories with permissive / Creative Commons licences.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import time
from pathlib import Path
from urllib.parse import quote

import requests

API = "https://api.github.com"
RAW = "https://raw.githubusercontent.com"
DEFAULT_QUERIES = [
    "nightcore",
    "nightcore music",
    "speed up electronic music",
    "rhythm game music",
    "osu songs mp3",
    "electronic music mp3",
]
AUDIO_EXTS = (".mp3", ".ogg")
MIN_BYTES = 150 * 1024
MIN_SECONDS, MAX_SECONDS = 30, 480


class RateLimited(Exception):
    pass


class OutOfTime(Exception):
    pass


def make_session() -> requests.Session:
    s = requests.Session()
    s.headers.update({
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
        "User-Agent": "prism-song-fetcher",
    })
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        s.headers["Authorization"] = f"Bearer {token}"
    return s


def api_get(s: requests.Session, url: str, **params) -> dict | list | None:
    for attempt in range(3):
        try:
            r = s.get(url, params=params or None, timeout=30)
        except requests.RequestException as exc:
            print(f"  ! network error {exc}; retrying", file=sys.stderr)
            time.sleep(2 ** attempt)
            continue
        if r.status_code == 200:
            return r.json()
        if r.status_code in (403, 429):
            remaining = r.headers.get("X-RateLimit-Remaining")
            if remaining == "0":
                raise RateLimited(r.headers.get("X-RateLimit-Reset", "?"))
            if r.status_code == 429 or "rate limit" in r.text.lower():
                time.sleep(5 * (attempt + 1))  # secondary rate limit: back off
                continue
            return None  # access blocked / forbidden repository: skip it
        if r.status_code in (404, 409, 422):
            return None
        time.sleep(2 ** attempt)
    return None


def search_repos(s, query: str, per_page: int = 20) -> list[dict]:
    data = api_get(s, f"{API}/search/repositories", q=query, sort="stars", order="desc", per_page=per_page)
    return (data or {}).get("items", []) if isinstance(data, dict) else []


def repo_info(s, full_name: str) -> dict | None:
    data = api_get(s, f"{API}/repos/{full_name}")
    return data if isinstance(data, dict) else None


def list_audio(s, full_name: str, branch: str, max_bytes: int) -> list[dict]:
    data = api_get(s, f"{API}/repos/{full_name}/git/trees/{quote(branch, safe='')}", recursive="1")
    if not isinstance(data, dict):
        return []
    out = []
    for item in data.get("tree", []):
        if item.get("type") != "blob":
            continue
        path = item.get("path", "")
        size = int(item.get("size") or 0)
        if path.lower().endswith(AUDIO_EXTS) and MIN_BYTES <= size <= max_bytes:
            out.append({"path": path, "size": size})
    return out


def clean_name(stem: str) -> tuple[str, str]:
    s = stem.replace("_", " ")
    s = re.sub(r"\s+", " ", s)
    s = re.sub(r"\((official|lyrics?|audio|video|hq|hd)[^)]*\)", "", s, flags=re.I)
    s = re.sub(r"\[(?!nightcore)[^\]]*\]", "", s, flags=re.I).strip(" -_")
    s = re.sub(r"^\d+[\s.\-_]+", "", s)  # leading track numbers
    for sep in (" - ", " – ", " — "):
        if sep in s:
            a, t = s.split(sep, 1)
            if a.strip() and t.strip():
                return a.strip(), t.strip()
    return "Unknown Artist", s.strip() or "Untitled"


def read_metadata(path: Path) -> tuple[float, str | None, str | None]:
    """Return (duration_seconds, artist, title); duration 0 means undecodable."""
    try:
        import mutagen

        f = mutagen.File(str(path), easy=True)
        if f is None or f.info is None:
            return 0.0, None, None
        length = float(getattr(f.info, "length", 0.0) or 0.0)
        artist = title = None
        if f.tags:
            artist = (f.tags.get("artist") or [None])[0]
            title = (f.tags.get("title") or [None])[0]
        return length, artist, title
    except Exception:
        return 0.0, None, None


def download(s, full_name: str, branch: str, path: str, dest: Path, max_bytes: int) -> bool:
    url = f"{RAW}/{full_name}/{quote(branch)}/{quote(path)}"
    headers = {"User-Agent": "prism-song-fetcher"}
    try:
        with requests.get(url, stream=True, timeout=60, headers=headers) as r:
            if r.status_code != 200:
                return False
            total = 0
            with open(dest, "wb") as fh:
                for chunk in r.iter_content(64 * 1024):
                    total += len(chunk)
                    if total > max_bytes:
                        raise ValueError("too large")
                    fh.write(chunk)
        head = dest.read_bytes()[:64]
        if head.startswith(b"version https://git-lfs"):
            raise ValueError("git-lfs pointer")
        return True
    except Exception as exc:
        print(f"  - skip {path}: {exc}", file=sys.stderr)
        dest.unlink(missing_ok=True)
        return False


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--query", "-q", action="append", default=[], help="repository search query (repeatable)")
    ap.add_argument("--repo", "-r", action="append", default=[], help="owner/repo to pull from directly (repeatable)")
    ap.add_argument("--limit", "-n", type=int, default=12, help="max songs to download (default 12)")
    ap.add_argument("--per-repo", type=int, default=3, help="max songs taken from one repository")
    ap.add_argument("--max-mb", type=float, default=12.0, help="skip files larger than this (MB)")
    ap.add_argument("--out", "-o", default="build/downloads")
    ap.add_argument("--max-minutes", type=float, default=10.0, help="overall time budget")
    ap.add_argument("--no-defaults", action="store_true", help="do not fall back to the default queries")
    args = ap.parse_args(argv)

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    max_bytes = int(args.max_mb * 1024 * 1024)
    s = make_session()
    if "Authorization" not in s.headers:
        print("[fetch_songs] GITHUB_TOKEN not set: anonymous API calls are heavily rate-limited.")

    queries = [q for q in args.query if q.strip()]
    if not args.no_defaults:
        queries += [q for q in DEFAULT_QUERIES if q not in queries]

    manifest: list[dict] = []
    hashes: set[str] = set()
    seen_repos: set[str] = set()

    deadline = time.monotonic() + args.max_minutes * 60

    def take_from_repo(full_name: str, branch: str) -> None:
        if time.monotonic() > deadline:
            raise OutOfTime()
        if full_name in seen_repos:
            return
        seen_repos.add(full_name)
        files = list_audio(s, full_name, branch, max_bytes)
        if not files:
            return
        print(f"[fetch_songs] {full_name}: {len(files)} candidate file(s)")
        taken = 0
        for f in files:
            if len(manifest) >= args.limit or taken >= args.per_repo or time.monotonic() > deadline:
                return
            ext = Path(f["path"]).suffix.lower()
            dest = out / f"song_{len(manifest):02d}{ext}"
            if not download(s, full_name, branch, f["path"], dest, max_bytes):
                continue
            digest = hashlib.sha1(dest.read_bytes()).hexdigest()
            length, artist, title = read_metadata(dest)
            if digest in hashes or not (MIN_SECONDS <= length <= MAX_SECONDS):
                reason = "duplicate" if digest in hashes else f"bad length {length:.0f}s"
                print(f"  - skip {f['path']}: {reason}")
                dest.unlink(missing_ok=True)
                continue
            hashes.add(digest)
            fa, ft = clean_name(Path(f["path"]).stem)
            entry = {
                "file": str(dest),
                "artist": (artist or fa).strip()[:80],
                "title": (title or ft).strip()[:100],
                "source": f"https://github.com/{full_name}/blob/{branch}/{f['path']}",
                "duration_s": round(length, 1),
            }
            manifest.append(entry)
            taken += 1
            print(f"  + {entry['artist']} - {entry['title']} ({length:.0f}s, {f['size'] / 1e6:.1f} MB)")

    try:
        for full in args.repo:
            if len(manifest) >= args.limit:
                break
            info = repo_info(s, full.strip())
            if info:
                take_from_repo(info["full_name"], info.get("default_branch", "main"))
            else:
                print(f"[fetch_songs] repo not found: {full}")
        for q in queries:
            if len(manifest) >= args.limit:
                break
            print(f"[fetch_songs] searching: {q!r}")
            for repo in search_repos(s, q):
                if len(manifest) >= args.limit:
                    break
                if repo.get("size", 0) == 0:
                    continue
                take_from_repo(repo["full_name"], repo.get("default_branch", "main"))
    except RateLimited as exc:
        print(f"[fetch_songs] GitHub rate limit reached (resets at {exc}); keeping what we have.")
    except OutOfTime:
        print("[fetch_songs] time budget used up; keeping what we have.")

    (out / "manifest.json").write_text(json.dumps(manifest, indent=2, ensure_ascii=False))
    print(f"[fetch_songs] downloaded {len(manifest)} song(s) into {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
