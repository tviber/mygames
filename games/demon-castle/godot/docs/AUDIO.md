# Audio pipeline and runtime

This document covers the generated music/SFX, the reproducible build tool, and
the `AudioManager` integration contract for Godot 4.7.2.

## Current output

The checked-in audio was generated from the 17 MIDI files in `original/audio`
with FluidSynth 2.6.3 and GeneralUser GS 2.0.3.

- 17 music cues in `res://assets/audio/music/`
- 13 procedural SFX in `res://assets/audio/sfx/`
- OGG Vorbis, 44.1 kHz, stereo
- 17,470,481 bytes total (16.66 MiB)
- Music normalized near -18 LUFS with true peak below -1.5 dBFS
- Machine-readable report: `res://assets/audio/audio_manifest.json`

The source list, editorial titles, loop choices and render settings are in
`scripts/audio/midi_manifest.json`.

## Music map

| File | Source | Editorial title | Intended use | Loop |
|---|---|---|---|---|
| `00-title.ogg` | `0.mid` | Blood Moon Overture | Title and prayer reward | yes |
| `01-battle.ogg` | `1.mid` | Battle at the Gate | Normal battle | yes |
| `02-boss.ogg` | `2.mid` | Lord of the Crimson Keep | Named/story boss | yes |
| `03-victory.ogg` | `3.mid` | Victory | Victory jingle | no |
| `04-battle-alt.ogg` | `4.mid` | Ambush | Alternate/special battle | yes |
| `10-gate.ogg` | `10.mid` | Approach to the Castle | Gate/castle entrance | yes |
| `11-time-gate.ogg` | `11.mid` | Beyond the Time Gate | Time-gate/dark realm | yes |
| `12-sorrow.ogg` | `12.mid` | A Memory in Sorrow | Story/memory scenes | yes |
| `13-clocktower.ogg` | `13.mid` | The Ashen Clocktower | Clocktower | yes |
| `14-catacomb.ogg` | `14.mid` | The Sunken Catacombs | Catacombs | yes |
| `15-sanctuary.ogg` | `15.mid` | Sanctuary | Prayer/safe rooms | yes |
| `16-explore.ogg` | `16.mid` | Halls of the Castle | Castle/gallery exploration | yes |
| `17-final-maze.ogg` | `17.mid` | The Endless Night Labyrinth | Final maze/throne approach | yes |
| `18-graveyard.ogg` | `18.mid` | The Graveyard Road | Graveyard/exterior | yes |
| `19-dracula.ogg` | `19.mid` | Dracula's Judgment | Dracula battle | yes |
| `20-ending.ogg` | `20.mid` | Dawn After the Night | Ending/credits | yes |
| `21-intro.ogg` | `21.mid` | Prologue: The Summons | Prologue/opening story | yes |

Titles are editorial labels for this remake, not official track names.

### Current area mapping

`AudioManager.play_theme("area", area_id)` maps the current six areas as follows:

| Area | Theme |
|---|---|
| `gate` | `10-gate` |
| `catacomb` | `14-catacomb` |
| `clocktower` | `13-clocktower` |
| `gallery` | `16-explore` |
| `library` | `12-sorrow` |
| `throne` | `17-final-maze` |

Prayer/safe rooms use `15-sanctuary`. The mapping is an adaptation of the
current compressed room route, not a one-to-one reproduction of every original
scene assignment.

## Build

Requirements:

- Python 3.10 or newer
- `ffmpeg` and `ffprobe` on `PATH`
- FluidSynth and GeneralUser GS, either installed or downloaded by the tool

Build all music and SFX:

```powershell
python scripts/audio/build_music.py --force
```

Rebuild one category:

```powershell
python scripts/audio/build_music.py --music-only --force
python scripts/audio/build_music.py --sfx-only --force
```

Verify existing outputs without rendering:

```powershell
python scripts/audio/build_music.py --verify-only
```

The tool searches in this order:

1. `FLUIDSYNTH_BIN` / `DEMONCASTLE_SF2`
2. The system `PATH`
3. `%TEMP%\demoncastle-audio` or `--cache-dir`
4. Automatic download on Windows x64

The 32 MB SoundFont is never copied into the repository. The build pins
GeneralUser GS 2.0.3 by SHA-256 and FluidSynth 2.6.3 by archive SHA-256.

### Processing chain

1. FluidSynth renders MIDI to 44.1 kHz stereo 16-bit PCM with GeneralUser GS.
2. A -30 dBFS tail gate finds the last audible frame after MIDI end-of-track.
3. Tail padding is 0.12 seconds; the result is not allowed to keep FluidSynth's
   long synthetic silence.
4. Integrated loudness is measured with FFmpeg `ebur128`.
5. Static gain targets -18 LUFS while capping true peak at -1.5 dBFS.
6. Music gets a 15 ms fade-in and 50 ms loop fade-out, or an 80 ms one-shot
   fade-out.
7. FFmpeg encodes OGG Vorbis at quality 5 and writes metadata.
8. Every output is checked for Vorbis, 44.1 kHz, stereo, duration and peak.

The MIDIs contain no usable loop markers. Loop boundaries are therefore
best-effort: the complete musical body is trimmed and short fades avoid clicks.
If a future source supplies exact loop points, add them to the manifest and
runtime playbook rather than assuming the file end is musically ideal.

## SFX map

| Name | Use |
|---|---|
| `confirm` | Confirm/accept |
| `cancel` | Back/cancel |
| `cursor` | Menu cursor movement |
| `hit` | Normal impact |
| `critical` | Heavy/critical impact |
| `guard` | Guard/shield hit |
| `heal` | Healing/skill shimmer |
| `pickup` | Treasure or item pickup |
| `door` | Door/gate |
| `encounter` | Encounter transition |
| `save` | Save/prayer confirmation |
| `defeat` | Party defeat |
| `flee` | Escape |

All SFX are generated in-house from oscillators, envelopes and filtered noise;
they do not use sampled third-party assets.

## AudioManager API

File: `res://scripts/core/audio_manager.gd`

The script extends `Node` and is intentionally **not** registered as an
autoload. Attach it once to a persistent node (normally the main scene root):

```gdscript
var audio: Node

func _ready() -> void:
	audio = load("res://scripts/core/audio_manager.gd").new()
	audio.name = "AudioManager"
	add_child(audio)
	audio.play_theme("title")
```

Public API:

```gdscript
signal theme_changed(track_id: String)

func play_theme(theme: String, area_id: String = "", force_restart: bool = false) -> bool
func play_room(room_data: Dictionary) -> bool
func play_sfx(sfx_name: String, volume_db: float = 0.0, pitch_scale: float = 1.0) -> bool
func stop_theme(fade_seconds: float = 0.5) -> void
func set_theme_paused(paused: bool = true) -> void
func is_theme_paused() -> bool
func current_theme() -> String
func refresh_settings() -> void
```

Supported theme keys:

`title`, `battle`, `boss`, `victory`, `battle_alt`, `gate`, `time_gate`,
`sorrow`, `clocktower`, `catacomb`, `safe`/`sanctuary`, `explore`,
`final_maze`, `graveyard`, `dracula`, `ending`, `intro`/`prologue`, and
`area`.

Typical wiring:

```gdscript
audio.play_theme("title")
audio.play_theme("intro")
audio.play_theme("battle")
audio.play_theme("boss")
audio.play_theme("victory")
audio.play_theme("safe", area_id)
audio.play_theme("area", area_id)
audio.play_theme("ending")
audio.play_sfx("confirm")
```

`play_room(room_data)` is the preferred exploration entry point: it checks the
room ID override first, then `safe`, then `area`.

The manager creates `Music` and `SFX` buses at runtime and routes both to
`Master`. No audio bus layout file or `project.godot` edit is required.

### Crossfade and SFX behavior

- Two music players provide a 0.7-second crossfade.
- Switching to the same active track is a no-op unless `force_restart` is true.
- A one-shot track clears `current_theme()` when it finishes.
- Ten pooled SFX players prevent common effects from cutting each other off.
- Unknown theme/SFX names safely return `false`.
- `set_theme_paused(true)` pauses the music stream without losing its position.

### Volume settings

The manager reads `GameState.settings` and adds these fields when absent:

| Key | Default | Range |
|---|---:|---:|
| `master_volume` | 0.85 | 0.0-1.0 |
| `music_volume` | 0.72 | 0.0-1.0 |
| `sfx_volume` | 0.82 | 0.0-1.0 |

The existing booleans `music` and `sfx` still override their category when
false. Call `refresh_settings()` after a settings screen changes values; the
manager also refreshes on `GameState.state_changed`.

## Licensing and provenance

- The original MIDI arrangements and the associated game remain the property
  of their original rights holders.
- The generated OGG music is a derivative adaptation for this non-commercial
  fan remake. Do not represent it as original or public-domain music.
- GeneralUser GS 2.0.3 permits use in private or commercial music projects and
  allows modification/distribution, but its own license states that the origin
  of every contained sample is not 100% documented. Do not claim every
  SoundFont sample is public domain.
- FluidSynth is an LGPL tool used at build time; it is not bundled in this
  repository.
- Procedural SFX are generated by `scripts/audio/build_music.py`.

## Validation

```powershell
python scripts/audio/build_music.py --verify-only
ffprobe -v error -show_entries stream=codec_name,sample_rate,channels -of json godot\assets\audio\music\00-title.ogg
& .\.tools\godot\Godot_v4.7.2-stable_win64_console.exe --headless --path godot --script res://scripts/core/audio_manager.gd --check-only
```

Known limitations:

- GeneralUser GS is an interpretation of the MIDI, not the original phone
  synth or a recovered master recording.
- Exact seamless looping cannot be guaranteed without authored loop points.
- Runtime wiring is intentionally left to the main-scene owner.
