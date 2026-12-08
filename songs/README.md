# Your songs

Put audio files here: `.mp3`, `.m4a`, `.mp4` (audio is taken from video),
`.ogg`, `.wav`, `.flac` or `.opus`. From your phone, open this folder on
GitHub and tap **Add file → Upload files**.

Every APK build (Prism and Prism Dev) turns each file into Easy, Medium,
Hard and Tech beatmaps. The maps come from the song's own beats, with BPM
and the strongest drum and melody hits detected automatically. The audio is
normalized to -14 LUFS. The song then appears in the game's song list.

To set the name shown in the game, add a JSON file with the same name as
the song, for example `download.json` next to `download.m4a`:

```json
{ "title": "Song Name", "artist": "Artist", "genre": "Custom" }
```

Without one, the title and artist come from the file's tags, or else from
its file name (`Artist - Title.mp3`). To set cover art, add an image with
the same name as the song (`download.jpg` or `.png`).

Songs for the dev build only go in the private `Prism-Dev` repo's `songs/`
folder. They use the same format, and the public `Prism.apk` never includes
them.
