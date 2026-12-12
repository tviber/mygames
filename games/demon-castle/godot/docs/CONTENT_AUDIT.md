# Content audit

Snapshot: 2026-12-12. This audit compares the current Godot remake with the
original assets under `original/`.

## Current playable content

| Content | Count |
|---|---:|
| Defined areas | 13 |
| Walkable rooms | 78 |
| Main-route reachable rooms | 66 |
| Intentionally unreachable original variants | 12 |
| Curated story rooms | 26 |
| Added original-route rooms | 52 |
| Full-room HD backgrounds | 78 |
| Characters | 6 |
| Enemy definitions | 67 (41 animated sheets; includes 33 `orig-*`, 5 boss, 7 `event`, 5 prologue variants) |
| Encounters | 164 |
| Equipment | 57 |
| Items | 22 |
| Skills | 15 |
| Cutscenes | 28 |
| Intro slides | 4 |
| Ending lines | 7 |
| Prayer/safe rooms | 11 |
| Paid heal NPCs | 3 (`library-seal`, `orig-32`, `orig-53`) |
| Final-maze switch shortcuts | 1 (`orig-61` → `orig-65`, flag `mazeShiftUnlocked`) |
| Music cues recovered and rendered | 17 |
| Animated enemy sheets | 41 (idle + attack, 4 frames each; shared across remaining enemies) |

Original source inventory:

| Source type | Count |
|---|---:|
| Map files | 78 |
| Scene scripts (`.sce`, plus `event.bin`) | 111 |
| Fighter images | 54 |
| Sprite images | 27 |
| Face images | 13 |
| Effect images | 67 |
| MIDI files | 17 |

Physical map coverage is now **78/78**. The remake uses the original
`mapdata`/`mappic` layout and collision for every route-plan room. Every
walkable room now has a structure-preserving full-room HD background and the
runtime uses `atlas=0`; no room depends on the low-resolution tile atlas.

## Route integration

- `scripts/merge_original_route.py` merges the deterministic route plan into
  `game_data.json` without deleting existing curated room IDs or save-facing
  story keys.
- Existing room exits are preserved so the current boss/key flow remains
  playable. Route-plan exits are appended for the remaining original rooms.
- Added route exits into the final maze require `sigilIce` and `sigilFire`.
  Post-game/time-gate and variant rooms require `draculaDefeated`.
- `analysis/route-merge-report.md` records room counts, new entrances and the
  intentional unreachable set.
- The original-route-only unreachable rooms are `orig-3` and
  `orig-101` through `orig-111`. They remain built and visible in data for
  completeness, but are marked `unreachableByDesign`.

## Current room-to-source map notes

Curated room IDs remain stable for save compatibility, while boss beats now
follow their original scene locations. The old custom sanctum rooms are kept as
search, memory or corridor spaces instead of hosting bosses that belong
elsewhere.

Examples:

| Room | Source map | Original meaning | Current story role |
|---|---:|---|---|
| `library-seal` | 31 | Sealed library | Ice apostle sanctum |
| `catacomb-sanctum` | 19 | Storeroom | One-time sunken search room |
| `orig-38` | 38 | Clocktower room | Fire apostle encounter |
| `orig-55` | 55 | Dracula's tomb | Fallen William encounter |
| `orig-66` | 66 | Dracula's hall | Final Dracula encounter |

The original-route rooms preserve their own source scene names and areas.
Returning from `orig-66` requires `draculaDefeated`; the old self-loop has been
removed. Boss routing is enforced by both content validation and integration
tests.

## Scene-event conversion

`analysis/scene-events.json` now contains all 111 parsed scenes, 5,373 commands,
241 hotspots, 262 sprites, shops, heals, fights, transitions, guards and the
original fighter/item tables. The current runtime consumes a curated subset:

- key boss events and cutscenes
- room-specific original shop stocks and price overrides from `original_services.json`
- original prayer rewards, one-time blessings and nested lottery tables
- paid heal NPCs on source scenes 31 (`library-seal`), 32 (`orig-32`) and 53 (`orig-53`)
- final-maze switch shortcut (`orig-61` → `orig-65` gated by `mazeShiftUnlocked`)
- post-game Time Gate trial encounters (`orig-70`–`orig-74`)
- prayer/safe hubs
- treasure/search interactions on selected rooms
- random-encounter pools per area

Not yet converted into reusable actions:

- arbitrary NPC dialogue trees
- every conditional door and one-time reward guard
- equipment and collectible reward mappings needed to enable every original shop and lottery branch
- full multi-state scene-variant switching for scenes 60–93 / 124
- ending variants

## Enemy and character gap

The original `fighter` directory has 54 PNGs. The current game has 67 enemy
definitions covering 164 encounters (41 redrawn 4-frame idle/attack sheets,
including 33 `orig-*` original-route variants, 5 bosses and 7 `event` variants,
plus 8 mid/late-game original archetypes and other variants reusing matching
sheets via `sprite_id`):

- Base sheets (11): `bone-knight`, `gargoyle`, `wraith`, `mirror-knight`, `ember-gargoyle`, `abyss-wraith`, and five bosses
- Expanded 8 (reuse base sheets via `sprite_id`): `blood-bat`, `frost-mage`, `flame-skeleton`, `blood-knight`, `crimson-gargoyle`, `alchemy-golem`, `shadow-reaper`, `time-guardian`
- Original-route variants (33): 30 `orig-*` definitions with dedicated sheets, plus `orig-demon-chest`, `orig-dread-lord`, `orig-demon-angel` reusing sheets
- Story variants (15): 7 `event-*`, 5 `prologue-*` and 3 `dracula-*` definitions reusing sheets

Around 13 of the 54 original fighter files still have no dedicated high-res
animation sheet yet.

Other source-art gaps:

- 27 original sprite sheets vs 6 current walk actors
- 13 original face images vs 6 current character portraits
- 67 original effect images without a systematic conversion pipeline

## Largest gap

The largest remaining gap is no longer map count. It is **scene-event fidelity
and roster coverage**:

- The 78-room graph is wired; canonical door projections reach 66 rooms, while
  12 rooms that are unreachable in the original data are retained for
  completeness.
- The final maze uses canonical room doors; the original scene-state variant
  graph (scenes 60-93 and 124) is preserved in `analysis/route-plan.json` but
  is not yet simulated at runtime.
- The 41 animated enemy sheets now map to the correct original fighter sprite
  IDs; the remaining original fighters still need names, stats, drops and
  encounter groups before they can become distinct enemies.
- All 78/78 walkable rooms currently have full-room HD redraws; the tile atlas
  remains only as a build-time reference and emergency fallback.

## Recommended next milestone

1. Simulate the original final-maze scene-state variants (`scene 60-93`, `124`)
   so the maze stops relying on collapsed canonical doors.
2. Map the remaining original equipment and collectible rewards, then enable the
   paid heal services and guarded treasure events that still depend on them.
3. Build out the remaining original `fighters` roster with names, stats, drops
   and encounter groups; add new animation assets only when the silhouette is
   genuinely distinct.
4. Add a post-game/time-gate route after `draculaDefeated`.
5. Install Godot Android export templates, JDK 17 and Android SDK/build-tools,
   then produce and device-test a debug APK.

Definition of a meaningful content milestone:

- every added room has a return path and a readable map
- safe/shop/prayer functions exist where the original script provides them
- keys, flags and one-time rewards cannot be duplicated or soft-locked
- scene variants no longer silently collapse into one door target
- enemy art reuse is intentional and documented
- no room claims to be faithful while using an unrelated map source
