# Sounds

`catalog.json` is the list of every sound the game uses: a key, a category (Music, Ambient, UI, World) and the source files. A key with several files is played as a random variant. `build.py` turns it into Roblox assets and `src/shared/configs/SoundCatalog.luau`.

```bash
python audio/build.py            # process everything, list what is not on Roblox yet
python audio/build.py --upload   # upload those, then regenerate SoundCatalog.luau
python audio/build.py --grant    # let the catalog's experiences use every upload
```

- **Uploaded audio is private.** It only plays in experiences given permission to use it. Without permission, Studio logs "The experience doesn't have access permission".
  - `catalog.json` lists those experiences in `experiences`, by universe ID, the number in the Creator Dashboard URL.
  - Each new upload is shared with them automatically.
  - After adding another experience, run `--grant` (or `--grant <universe id>`).

- The script needs `pip install numpy soundfile`.
- Source files are looked up in `petrolsoiunds`, `New folder`, `newsoundsbomb` and `newsoundsbomb/New folder`, in that order (`sourceDirs` in `catalog.json`). Processed copies are written to `sound-build`. These folders sit outside the repo, two levels above it; the paths in `catalog.json` are relative to this folder.
- **The same audio is never uploaded twice.** Before anything goes up, it is checked against every sound already on Roblox, and a match reuses that asset instead. A match is any of:
  - a byte-for-byte copy under another name (a renamed file in `New folder`);
  - the same file's twin in another format (the pack ships many sounds as both `X.wav` and `X.mp3`);
  - an identical waveform.
- Each reuse is recorded in `uploaded.lock.json` with `duplicateOf`.
- **Sounds put up by hand.** `{ "file": "X.wav", "asset": "123" }` in a sound's `files` is a sound already on Roblox, uploaded as the file is (through Studio's Asset Manager, say).
  - It plays as that asset, and is never processed or uploaded.
  - Its `Volume` is worked out from the file as it plays, so the file must still be in a source folder.
  - It is not in `uploaded.lock.json`, so `--check` and `--grant` leave it be. Whoever uploaded it shares it: an upload owned by the game's own owner (its group) needs no sharing.
- Music WAVs too big for Roblox's 20 MB limit are encoded to Ogg Vorbis. An encode from an earlier run is reused only if the `.sha256` file next to it says it came from the same source file.
- A key with several music files, such as `MusicNight`, is a playlist.
- Sound effects are trimmed of silence, peak-normalised to -1 dBFS and written as 16-bit. World (3D) sounds are also folded to mono. Music is uploaded untouched.
- Each variant's `Volume` in `SoundCatalog.luau` is worked out from its loudness, so variants within a category play at about the same level. Tune by ear with each category's `targetRms` in `catalog.json`.
- `uploaded.lock.json` maps each processed file's hash to its asset id. Only new or changed files are uploaded, so re-running costs no quota.
- The Open Cloud key comes from the `ROBLOX_ASSET_KEY` environment variable. It needs Assets read and write.

`MusicController` (`src/client/systems/music`) plays the music. It shuffles `MusicDay` (the day tracks) by day and `MusicNight` (the night tracks) by night, and plays `MusicBoss` while `BossAlive` is true, crossfading between them. To change what plays, edit those keys' files in the catalog. None of it plays during the spawn intro. The intro's camera path plays `CutsceneIntro`; when the intro ends, `AfterSpawnMusic` plays once, and the playlist fades in as it dies away.

In gameplay code, use these:
- `SoundController:Play(key, where?, { gap, max, volume, pitch })` plays a sound once, in 2D or at a position, part or model. It is skipped when the camera is out of earshot, when the same key started less than `gap` seconds ago, or when `max` copies are already playing.
- `SoundController:Loop(key, part)` returns a function that stops the loop.
- Zombie sounds all go through `npc-system/functions/zombieSounds.luau`. Each zombie type has its own voice there (`VOICES`): catalog keys such as `BlimeGroan`, `TankostyAttack` and `BossDeath`.

`SoundController:GetSound("BlimeDeath")` also plays any catalog key. Catalog keys are looked up first; a name that is not one falls back to the place's `ReplicatedStorage.Assets.Sounds`. Catalog sounds play through SoundGroups named after their category in SoundService.
