# Prism

A neon 3D tunnel aim-rhythm game for Android, built with Godot 4.3. Notes fly down an
octagonal prism tunnel toward a glowing 3x3 grid. Steer the gold cursor onto each magenta
note as it reaches the grid. GitHub Actions builds the whole project in the cloud:
beatmaps, Godot import and a signed Android APK. You do not need a PC.

![Screens](docs/screenshots.png)

## Release builds

* **Bundled music is original.** The public `Prism.apk` ships only songs synthesised by
  `tools/make_starter_track.py` (Prism Drive, Glass Horizon, Voltage Bloom) plus
  anything in `songs/`. The CI fetches osu! songs only for the private dev build.
  Players get everything else on the phone from the Online Hub.
* **Versioned release:** go to **Actions → Build Prism APK → Run workflow** and set
  `release_version` (e.g. `1.0.0`). This publishes **Prism v1.0.0** under tag
  `v1.0.0`, alongside the rolling `latest` build.
* **Signing with your own key:** add the repository secrets `ANDROID_KEYSTORE_BASE64`
  (`base64 -w0 my.keystore`), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and
  (if different) `ANDROID_KEY_PASSWORD`. The public build then exports in release
  mode with that key. Without the secrets it keeps using the cached generated key.
  Changing keys means players uninstall the old build once.
* **Credits & Privacy:** see Settings → Profile & Data. Fonts: Inter and Chakra
  Petch (SIL OFL 1.1), in `game/fonts/`.

## Install it on your phone

1. Open the repository's **Releases** page and tap **Prism.apk** under the release named
   **Prism — latest build**.
2. Open the downloaded file. The first time, Android asks you to allow
   "Install unknown apps" for your browser or Files app.
3. Each new build signs with the same cached debug key, so it installs over the previous
   version as an update.

You can also download the APK from the **Prism-apk** artifact on any workflow run.

## Private dev build (Prism Dev)

A second APK, **PrismDev.apk**, is built from exactly the same code and
published only to the private `Prism-Dev` repository, so only its owner can
download it. It installs as a separate app, **Prism Dev**
(`com.prism.rhythm.dev`), with a gold DEV icon, so it sits next to the normal
game. Its profiles and settings are separate from the normal game's.

Dev tools (all off in the normal `Prism.apk`):
* **AUTO:** a perfect bot plays any map, hold notes included. Tap to pause.
* **CLEAN:** hides the whole HUD for showcase recordings.
* **FROM 25/50/75%:** start a run part-way into the song.
* **FPS overlay**, **Unlock all achievements**, and build and commit info in
  Settings → Developer.

Autoplay and part-song runs show a results screen, but they are never saved to
PP, stats or achievements.

`Prism-Dev` checks this repo every two hours. When `main` has a new commit, it
calls this repo's `build_apk.yml` with `flavor: dev`, so the dev build always
matches the latest game. **Actions → Build Prism Dev → Run workflow** there
rebuilds it immediately. The dev code is behind the `dev` export feature tag
(`game/scripts/dev.gd`).

## Get more songs

**Popular (top 150):** the Online Hub opens on **Popular**, which lists the
150 most-played osu! songs (ranked or loved), ranked by plays. It has one
entry per song, and the top-played set wins when several mappers made the same
song. Tap **Download all** to queue every song you don't have yet. They
download one at a time while the Hub is open, convert into Easy/Medium/Hard/Tech
on the phone, and stay installed through app updates. Each build refreshes
the list (`fetch_songs.py --popular 150`).

**Library (about 500 songs):** each CI build makes a catalog of about 500
songs across all 14 genres (metadata only, about 60 KB) and puts it in the
APK. In the app, go to **Online Hub → Library**. Filter by genre, tap
**DOWNLOAD** on any song, or tap **Download next 10** to queue a batch.
Songs download on demand, which keeps the APK small. Putting all 500 inside
it would make it around 1 GB.

**Your own audio:** upload an `.mp3`, `.m4a` or `.mp4` to the
[`songs/`](songs/) folder on GitHub (**Add file → Upload files**). The next
build maps it in Easy, Medium, Hard and Tech. To set the title and artist,
add `<file>.json` next to it (see `songs/README.md`).

**On your phone:** open **Online Hub** in the app. Search, or tap a chip
(Nightcore, Camellia, Breakcore, Speedcore, Anime), then tap **DOWNLOAD**. Prism
fetches the `.osz` from a public osu! mirror, keeps only the audio and the
hardest difficulty's timing, and converts it on the phone into Normal and Hard
3x3 maps in `user://beatmaps/`. You don't need to rebuild the APK.

**In the APK build:** go to **Actions → Build Prism APK → Run workflow**:

| Input         | Default     | Meaning                                                         |
|---------------|-------------|-----------------------------------------------------------------|
| `song_genres` | all 14      | e.g. `nightcore,camellia,dnb,vocaloid` (blank = every genre)    |
| `song_query`  | blank       | Extra search terms mixed in, e.g. `kobaryo,xi`                  |
| `song_limit`  | `30`        | Maximum number of songs                                         |
| `min_bpm` / `max_bpm` | `140` / `300` | BPM range                                        |

The genres are Nightcore, Camellia, Breakcore, Speedcore, DnB, Hardstyle,
Frenchcore, Anime Openings, Vocaloid, Touhou Remix, J-Core, Chiptune,
Electronic and Dubstep. The fetcher cycles across genres, sorts by plays,
and takes at most two sets per mapper so a pack stays varied. Each song keeps
its artwork as `cover.jpg` (max 512 px), taken from the `.osu` `[Events]`
background or the largest image in the archive. Songs with no artwork get a
procedural neon cover. In-app Hub downloads keep their artwork too.

The pipeline searches the osu! mirrors NeriNyan, Nekoha, catboy.best and
osu.direct, in that order. If they fail, it falls back to openly licensed audio
from the Internet Archive. Note timing comes from the human-mapped `.osu`
`[HitObjects]`, thinned to each difficulty's density. BPM comes from
`[TimingPoints]`. Every track is normalized to -14 LUFS. Downloaded songs are
cached between CI runs, so the same set is never downloaded twice.

Every push to `main` also builds and publishes. Pull requests build the APK as an
artifact but do not publish a release.

## Difficulties and long notes

Every song comes in five difficulties:
* **Easy:** about one note per beat.
* **Medium:** about half beats.
* **Hard:** up to quarter-beat streams.
* **Tech:** technical maps. They add slider repeats and ends for irregular
  rhythm, and use off-grid half-cell positions with micro-spirals, reversals,
  snakes and cross jumps.
* **Insane:** the hardest. Up to 1/8-beat streams, slider rhythms, a 520 ms
  approach and jump-heavy patterns. Try it on the Online Hub's **Extreme**
  tab, which lists famous 6+ star maps such as KOCMOC.

Long osu! sliders become **hold notes**. Hit the head, then keep the cursor
on the beam until it ends; letting go breaks your combo.

## Profiles, PP and ranks

* Create several local profiles, each with a name and a badge color.
  Profiles & Rank shows career stats, top plays and the last 25 runs.
* Each ranked run earns **PP** based on the map's stars, accuracy (steeply
  rewarded near 100%), combo, and length. Speed mods add PP and No Fail
  costs 10%. A failed run earns nothing.
* **Total PP** counts your best play on each map. The top play counts 100%,
  the next 95%, then 90.25%, and so on, plus a small play-count bonus.
* **Achievements:** 22 of them, from First Light to Prismatic. The
  Profiles screen also has a **Hall of Fame** leaderboard for every profile
  on the device.
* **Mods:** Hidden (HD, +6% PP) and Mirror (MR), alongside No Fail and speed.
* Tiers: Unranked 0 · Bronze 25 · Silver 100 · Gold 250 · Platinum 500 ·
  Emerald 900 · Diamond 1500 · Master 2400 · Prism 3600.
* Switch a run to **CASUAL** in Song Select to practice without changing
  your ranked PP.
* Data lives in `user://profiles.json`, with an automatic `.bak` copy.
  Settings live in `user://settings.cfg`.

## How to play

* **Relative Trackpad (default):** drag anywhere on the screen. The cursor moves by your
  finger's motion × the Sensitivity setting, so your finger never covers the grid.
* **Direct Touch / Swipe:** the cursor follows your finger across the grid.
* **Side Joystick:** a virtual analog stick on the left or right. You can set
  it to floating or fixed, and adjust its radius, deadzone and curve. Its
  response is either Position (aim) or Velocity (steer). Switch modes in
  Settings or with the CTRL chip before a run.
* **Gamepad:** a Bluetooth or USB controller's left stick aims. Start pauses
  and Back restarts instantly.
* A note counts as a hit if the cursor is over it when it reaches the grid. Hits within
  50 ms score PERFECT, within 90 ms GREAT, and the rest OK. A note missed by more than
  130 ms is a MISS.
* Grades: **SS** (100%, no misses), **S** ≥ 95%, **A** ≥ 90%, **B** ≥ 80%, **C**.
* **Presets:** these come first in Settings. Pick Balanced, Pro Trackpad,
  Joystick Aim, Joystick Steer, Direct Touch Casual, Minimal, Max Visuals or
  Battery Saver, or save your own.
* **Joystick and sensitivity** are in Settings → Controls. You can also tap
  the **Controls** button in Song Select or use the pause menu's quick
  settings.
* **Settings** is a slide-out drawer with search. It has four sections:
  * **Audio & Sync:** volumes, hit sound, offset and the tap calibrator.
  * **Controls & Feel:** control mode, sensitivity, approach time, hit
    window and haptics.
  * **Display & Visuals:** FPS (60, 90, 120 or uncapped), glow, FOV kick,
    trail and the hit-error bar.
  * **Profile & Data:** profile tools and resets.
* **Skins** has four tabs: Background, Cursor, Notes & Grid, and HUD. A live
  autoplay preview shows every change.
  * **Cursor:** presets (Prism Orb, Soft Glow, Crisp Dot, Star) or your own
    image, with size, color and trail length.
  * **Notes:** Neon, Solid, Thin Frame, Gradient, Directional, or your own
    image.
  * **Grid:** the 3x3 lines are off by default for a minimal look; choose
    None, Corners, Border or Full Grid.
  * **Background:** stacked layers (Tunnel, Chevron, Rays, Nebula, an image,
    or the song cover) with dim and an RGB/opacity tint.
  * Imported images are copied to `user://skins/cursors|notes|backgrounds/`.
* **HUD:** toggle the combo, accuracy, grade, score, counters, bars, the
  millisecond hit-error bar and the FOV pulse.
* **Results** shows the grade, accuracy, max combo, PP gained, your average
  hit offset (ms) and unstable rate. Retry restarts instantly in place.

## Repository layout

```
.github/workflows/build_apk.yml   cloud pipeline: songs → beatmaps → Godot import → APK → Release
game/                             Godot 4.3 project (Mobile renderer, landscape, immersive)
  project.godot, export_presets.cfg
  beatmaps/starter_track/         synthesized "Prism Drive" track + map (always bundled)
  scenes/  scripts/  shaders/  icons/  data/
  tests/run_tests.gd              headless test suite (CI runs it before exporting)
tools/
  requirements.txt
  fetch_songs.py                  osu! mirrors (+ archive.org fallback) → audio + .osu + cover; --catalog N
  covers.py                       cover optimisation + procedural neon covers
  make_menu_music.py              synthesises the seamless menu loop
  osu_format.py                   .osu / .osz reader shared by the tools
  generate_maps.py                .osu timing or librosa onsets → Normal/Hard map.json + -14 LUFS ogg
  make_starter_track.py           re-synthesizes the offline starter track
  make_icon.py                    re-renders the launcher icons
  make_dev_icons.py               stamps the DEV badge on the icons (dev build only)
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
python tools/fetch_songs.py --query "nightcore,camellia" --limit 5 --min-bpm 150
python tools/fetch_songs.py --source archive --query chiptune
python tools/generate_maps.py --input build/downloads --output game/beatmaps
```

Run the Godot tests with `godot --headless --path game -s res://tests/run_tests.gd`.

Most osu! beatmap audio is copyrighted. Keep APKs that contain fetched songs,
and songs you download in the app, for your own personal use.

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

## Credits

The Inter typeface is by Rasmus Andersson, and Chakra Petch is by Cadson Demak.
Both are licensed under the SIL Open Font License (`game/fonts/OFL-*.txt`).
