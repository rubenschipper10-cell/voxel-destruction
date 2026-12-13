# Voxel Destruction — v0.6.0

A first-person voxel city block that you can take apart. Everything is made
from code: coloured cubes, box buildings, box props and sounds. There are no
imported models, textures or audio files.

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

## What is in this version

- One town block: 10 structures (apartment, tower, warehouse, two-floor house,
  shop with a glass front, office block, garage, kiosk, low wall, overpass)
  and 66,068 solid cells in 0.5 m voxels.
- Real collapse: walls and floors need support. Slabs break off and fall, and
  a big fall can pull the next building down.
- Fire spreads through wood.
- 33 props: 3 cars, 4 lamps, 8 fence planks, 6 crates, a table, 2 chairs,
  8 gas barrels and a fuel tanker. Barrels fly away and explode.
- Five weapons: hammer, rocket launcher, C4, orbital laser, sonic gun.
- 11 sounds, all generated in code.
- Goal: blow up every fuel tank. The HUD shows the fuel tanks left and how
  much of the block is gone.
- Esc menu: graphics presets LOW / MEDIUM / HIGH / ULTRA, window mode,
  resolution and an update check.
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
| R | reload the rocket launcher |
| Esc | pause, graphics, updates |
| Alt+F4 | quit |

## Build and publish

```bash
godot --headless --path . --import
godot --headless --path . --export-release "Windows Desktop" build/windows/VoxelDestruction.exe
```

Publish a new version (sets the version, builds, zips, writes version.json,
makes the release with the exe, the zip and version.json):

```bash
python tools/publish.py 0.7.0
```

The script needs a GitHub token in `GH_TOKEN`. It asks for one when the
variable is empty.

Headless checks:

```bash
godot --headless --path . --script res://tools/smoke_test.gd
```

## Folder layout

```
project.godot           project settings, input map, rendering settings
export_presets.cfg      Windows Desktop preset (x86_64, one exe)
scenes/main.tscn        game root: lighting, city, props, debris, player, HUD
scenes/player.tscn      player body, capsule, head and camera
scripts/game.gd         game start, pause, HUD wiring
scripts/core/           updater and graphics settings
scripts/player/         first-person controller
scripts/weapon/         weapons, projectile, C4, orbital strike, sonic wave
scripts/world/          voxels, chunks, city, collapse, lighting, materials
scripts/props/          props and prop physics
scripts/debris/         rubble spawning and the body cap
scripts/fx/             dust, flash, fire
scripts/audio/          code-generated sounds
scripts/ui/             HUD, post effects, pause panel
shaders/                voxel and screen shaders
tools/                  smoke, collapse and stress tests, publish.py
source/                 v0.6.0 source archive (tar.xz)
```

## Performance notes

Target is 1080p at 60 FPS on an RTX 4050 (50 W). Measured headless on this
machine: worst full-collapse frame 22.3 ms, worst frame on the busy map
12.7 ms and p95 6.9 ms. If your frame rate is low, pick MEDIUM or LOW in the
Esc menu.
