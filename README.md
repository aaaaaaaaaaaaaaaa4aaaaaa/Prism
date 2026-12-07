# Prism

A neon 3D tunnel aim-rhythm game for Android, built with Godot 4.3. Notes fly down an
octagonal prism tunnel toward a glowing 3x3 grid. Steer the gold cursor onto each magenta
note as it reaches the grid. GitHub Actions builds the whole project in the cloud:
beatmaps, Godot import and a signed Android APK. You do not need a PC.

![Screens](docs/screenshots.png)

## Install it on your phone

1. Open the repository's **Releases** page and tap **Prism.apk** under the release named
   **Prism — latest build**.
2. Open the downloaded file. The first time, Android asks you to allow
   "Install unknown apps" for your browser or Files app.
3. Each new build signs with the same cached debug key, so it installs over the previous
   version as an update.

You can also download the APK from the **Prism-apk** artifact on any workflow run.

## Build a custom Nightcore song pack from the GitHub app

**Actions → Build Prism APK → Run workflow**, then set:

| Input        | Default     | Meaning                                         |
|--------------|-------------|-------------------------------------------------|
| `song_query` | `nightcore` | GitHub repository search used to find mp3/ogg   |
| `song_limit` | `12`        | Maximum number of songs to download             |

Every push to `main` also builds and publishes. Pull requests build the APK as an
artifact but do not publish a release.

## How to play

* **Relative Trackpad (default):** drag anywhere on the screen. The cursor moves by your
  finger's motion × the Sensitivity setting, so your finger never covers the grid.
* **Direct Touch:** the cursor jumps to the cell under your finger.
* A note counts as a hit if the cursor is over it when it reaches the grid. Hits within
  50 ms score PERFECT, within 90 ms GREAT, and the rest OK. A note missed by more than
  130 ms is a MISS.
* Grades: **SS** (100%, no misses), **S** ≥ 95%, **A** ≥ 90%, **B** ≥ 80%, **C**.
* **Settings** has the audio offset (−200 to +200 ms) with a tap calibrator, sensitivity
  (0.5x–3.0x), approach time and control mode.

## Repository layout

```
.github/workflows/build_apk.yml   cloud pipeline: songs → beatmaps → Godot import → APK → Release
game/                             Godot 4.3 project (Mobile renderer, landscape, immersive)
  project.godot, export_presets.cfg
  beatmaps/starter_track/         synthesized "Prism Drive" track + map (always bundled)
  scenes/  scripts/  shaders/  icons/
tools/
  requirements.txt
  fetch_songs.py                  GitHub REST search → mp3/ogg downloads + manifest.json
  generate_maps.py                librosa BPM/onset analysis → 3x3 map.json + 96k audio.ogg
  make_starter_track.py           re-synthesizes the offline starter track
  make_icon.py                    re-renders the launcher icons
```

## Beatmap format (`map.json`)

```json
{
  "title": "Song Title",
  "artist": "Artist Name",
  "bpm": 165.0,
  "offset_ms": 0,
  "approach_time_ms": 750,
  "difficulty": 5.2,
  "notes": [ { "time_ms": 1200, "x": 1, "y": 1 } ]
}
```

`x` runs 0–2 from left to right. `y` runs 0–2 from bottom to top (0 = bass, 2 = high
synths or vocals). Optional fields are `duration_ms`, `preview_ms` and `source`. The game
loads every folder that holds a `map.json` and an `.ogg` or `.mp3` file, from both
`res://beatmaps/` (bundled in the APK) and `user://beatmaps/` (the app's private storage).

## Run the tools locally

```bash
pip install -r tools/requirements.txt          # also needs ffmpeg on PATH
GITHUB_TOKEN=... python tools/fetch_songs.py --query "nightcore" --limit 5
python tools/fetch_songs.py --repo owner/repo --limit 5
python tools/generate_maps.py --input build/downloads --output game/beatmaps
```

Only download music you have the right to use. Many public repositories host copyrighted
audio. Prefer repositories with permissive or Creative Commons licenses, and keep
APKs that contain fetched songs for personal use.

## Brand palette

| Role                          | Color     |
|-------------------------------|-----------|
| Void / tunnel background      | `#090A0F` |
| Glass HUD panels (80%)        | `#131622` |
| Primary accent, grid          | `#00F0FF` |
| Notes, bass pulses            | `#FF2A85` |
| Cursor and trail              | `#FFE600` fading to `#00F0FF` |
| Miss / combo break            | `#FF334B` |
| Titles / secondary text       | `#F4F7FF` / `#8A94B0` |
