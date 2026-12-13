# Voxel Destruction — v0.7.1

A first-person voxel city block that you can take apart. The city, the props
and most sounds are made from code. The blast sound uses two public-domain
recordings from Wikimedia Commons.

Engine: **Godot 4.8-stable** (pinned). Language: GDScript. Renderer: Forward+
(Vulkan).

## Download and play

One file:
[VoxelDestruction.exe](https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/VoxelDestruction.exe)
(100 MB). Double-click it. The game data is inside the exe, so nothing needs
to be unpacked.

Windows may show "Windows protected your PC". Click **More info**, then
**Run anyway**. The exe has no signature.

Full start guide: [HOW-TO-PLAY.md](HOW-TO-PLAY.md).

## What is in v0.7.1

This version fixes the self-update. The old updater copied the new game file
over the running one in one step. When Windows blocked that copy, the game
started the old file again with no message. The helper now copies the new
file next to the old one, checks the size, and only then swaps the two files.
It retries and writes a log. If the swap still fails, the next start shows
what happened instead of looking like a finished update.

If you run v0.7.0 or older, install this build by hand one time. The old
updater is the broken part, so it cannot replace itself.

- **Rubble keeps its shape.** A wall comes down as flat slabs with jagged
  edges, a floor as thin plates and a corner as a corner. Glass breaks into
  small shards. Wood splits into long splinters.
- **Rubble breaks again.** A big piece that lands hard breaks into 3 to 8
  smaller pieces that keep their own shape.
- **Rubble settles.** A piece that almost stops snaps flat onto what is below
  it and goes to sleep, so a heap looks stacked and not mixed.
- **Weight per material.** A concrete slab falls fast and stops dead. A wood
  plank tumbles, bounces a little and slides further.
- **Dust and grit** come off every piece that hits something.
- **Reactions build up.** A cut floor or column sags for 0.2 to 0.6 s, drops
  grit and rumbles, and the part above leans towards the hole before it falls.
- **A real blast.** A bright hot core with a strong light flash, a thin
  shockwave ring, a low dust ring on the ground, thick smoke that rises and
  drifts for 4 to 8 s, sparks, and a white edge on the screen when you are
  close. The rocket, the C4, the fuel tanker and a gas barrel have different
  sizes.
- **New sound.** Blasts are four layers (thump, crack, tail, debris rain) plus
  a real recording. Pieces thud by material, many pieces add up to a rumble,
  and there is glass, wood, metal, a fire crackle loop and a low wind bed.
- **RESET MAP** in the Esc panel and on the R key. Every cell comes back, all
  fire and debris go, all props return, the goal goes to 0 and the player goes
  to the start point. It takes about 0.2 s and does not reload the scene.
- **The block percent** now counts only the cells that can be destroyed, so it
  can reach 100%.

The rest is the same as v0.6.0:

- One town block: 10 structures, 66,068 solid cells in 0.5 m voxels, 33 props,
  five weapons, fire that spreads through wood, gas barrels that fly and blow.
- Esc menu: LOW / MEDIUM / HIGH / ULTRA, window mode, resolution, update check.
- The game updates itself from the latest GitHub release.

## Controls

| Input | Action |
| --- | --- |
| W A S D | walk |
| Shift | run |
| Space | jump |
| Mouse | look |
| 1 to 5 | pick a weapon |
| Left click | use the active weapon |
| G | detonate all C4 charges |
| F | reload the rocket launcher |
| R | reset the map |
| Esc | pause, graphics, updates, RESET MAP |
| Alt+F4 | quit |

## Build and publish

```bash
godot --headless --path . --import
godot --headless --path . --export-release "Windows Desktop" build/windows/VoxelDestruction.exe
```

Publish a new version (sets the version, builds, zips, writes version.json,
makes the release with the exe, the zip and version.json):

```bash
python tools/publish.py 0.7.1
```

The script needs a GitHub token in `GH_TOKEN`. It asks for one when the
variable is empty.

Headless checks:

```bash
godot --headless --path . --script res://tools/smoke_test.gd
godot --headless --path . --script res://tools/collapse_test.gd
godot --headless --path . --script res://tools/stress_test.gd
```

## Folder layout

```
project.godot           project settings, input map, rendering settings
export_presets.cfg      Windows Desktop preset (x86_64, one exe)
scenes/main.tscn        game root: lighting, city, props, debris, player, HUD
scenes/player.tscn      player body, capsule, head and camera
scripts/game.gd         game start, reset, pause, HUD wiring
scripts/core/           updater and graphics settings
scripts/player/         first-person controller
scripts/weapon/         weapons, projectile, C4, orbital strike, sonic wave
scripts/world/          voxels, chunks, city, collapse, grouping, lighting
scripts/props/          props and prop physics
scripts/debris/         rubble pieces, settling, secondary break
scripts/fx/             blast, dust, grit, fire
scripts/audio/          layered code sounds and the real blast layer
scripts/ui/             HUD, post effects, pause panel, reset button
audio/                  two public-domain explosion recordings
shaders/                voxel and screen shaders
tools/                  smoke, collapse and stress tests, publish.py
```

## Sound sources

The blast mixes in two recordings that are in the **public domain** and need no
attribution:

- `Explosion-LS100155.ogg`, Wikimedia Commons
- `Explosion 10.ogg`, Wikimedia Commons

The files were trimmed and normalized. Every other sound is generated in
`scripts/audio/sfx.gd`.

## Performance notes

Target is 1080p at 60 FPS on an RTX 4050 (50 W). These are headless script and
physics timings on the build machine, not GPU frame rates:

| Check | v0.6.0 | v0.7.0 |
| --- | --- | --- |
| Full collapse, worst frame, 4 runs | 127.3 ms | 7.2 to 53.1 ms |
| Full collapse, p95 | 12.0 ms | 6.9 ms |
| Whole map busy, worst frame, 2 runs | 24.1 ms | 13.6 to 17.3 ms |
| Whole map busy, p95 | 7.1 ms | 6.9 ms |

The single worst frame depends on how much comes down at once. One heavy
collapse (2,971 to 3,072 cells in one fall) hit a 63 to 131 ms frame and a
37 ms collapse pass. v0.6.0 had the same one-off spike (127 ms and 38.6 ms) on
a smaller fall of 2,586 cells. The p95, the mean and the typical worst frame
did not get worse.

The new rubble is bigger pieces with exact shapes, so there are fewer physics
bodies than before and the frames are faster. If your frame rate is low, pick
MEDIUM or LOW in the Esc menu.
