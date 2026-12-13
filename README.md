# Voxel Destruction — v0.8.0

A first-person voxel city block that you can take apart. The city, the props
and most sounds are made from code. The blast sound uses two public-domain
recordings from Wikimedia Commons.

Engine: **Godot 4.8-stable** (pinned). Language: GDScript. Renderer: Forward+
(Vulkan).

## Download and play

One file:
[VoxelDestruction.exe](https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/VoxelDestruction.exe)
(105 MB). Double-click it. The game data is inside the exe, so nothing needs
to be unpacked.

Windows may show "Windows protected your PC". Click **More info**, then
**Run anyway**. The exe has no signature.

Full start guide: [HOW-TO-PLAY.md](HOW-TO-PLAY.md).

## What is in v0.8.0

Weapons, physics and effects. The look, the materials, the grade and the sound
balance are the same.

- **Screen shake is cut hard.** Travel is one third of the old value and it
  fades three times faster. The hammer and the rocket do not shake the view at
  all, and a blast farther away than 18 m does nothing. There is a new
  **SHAKE** slider in the Esc panel (0 to 100, default 25). At 0 the camera
  does not move, ever.
- **The orbital laser is gone**, key, beam and all.
- **New weapons.** Key 4 is a **nuke**: three shells, a huge staged blast, a
  mushroom cloud and a very bright flash. Key 6 is a **cluster bomb** that
  bursts in the air into ten bomblets. Key 7 is a **grenade** that bounces off
  walls and blows after 3 s or on a hard hit. The corner shows every weapon
  with its key and ammo.
- **Real rubble physics.** Every piece is one rigid body with a convex shape
  made from its own cells, a mass from its material and volume, and its own
  friction and bounce. Pieces hit each other, tip, roll and stack.
- **Weak points.** A hard landing breaks a piece by its material: concrete
  into a few flat slabs, wood into long splinters along the grain, glass into
  many small shards that scatter.
- **A heavy landing breaks the map.** A big slab that lands on a beam knocks
  the cells around it loose.
- **Support is a span, not a column.** A floor with its middle gone hangs on
  its edges, bends under the weight above it and breaks from the middle out.
  A diagonal only or a thin single bridge lets go.
- **Rubble rests.** Small pieces that stop merge into one still heap mesh, so
  the heap stays visible and costs no physics.
- **Much better blasts.** A layered fireball that cools white to orange to
  dark in 0.3 s, a real light flash with bloom, a shockwave that warps the
  picture behind it, a dust ring, thick smoke in several depths that drifts
  for 6 to 10 s, embers and glowing chunks that cool down. The nuke adds a
  stem, a cap, a wide base cloud and a long ground glow. Every weapon has its
  own size and colour.
- **A hard frame budget.** Debris work has a 4 ms budget per frame (one
  spawn or settle can finish just over the line). The nuke damage arrives in
  17 small batches over about 1.5 s.

Still here from v0.7.1: the fixed self-updater, RESET MAP, the city block, the
props, fire that spreads through wood and the gas barrels that fly and blow.

If you run v0.7.0 or older, install this build by hand one time. The old
updater is the broken part, so it cannot replace itself.

## Controls

| Input | Action |
| --- | --- |
| W A S D | walk |
| Shift | run |
| Space | jump |
| Mouse | look |
| 1 to 7 | pick a weapon |
| Left click | use the active weapon |
| G | detonate all C4 charges |
| F | reload the rocket launcher |
| R | reset the map |
| Esc | pause, graphics, SHAKE slider, updates, RESET MAP |
| Alt+F4 | quit |

## Build and publish

```bash
godot --headless --path . --import
godot --headless --path . --export-release "Windows Desktop" build/windows/VoxelDestruction.exe
```

Publish a new version (sets the version, builds, zips, writes version.json,
makes the release with the exe, the zip and version.json):

```bash
python tools/publish.py 0.8.0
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
scripts/weapon/         weapons, projectile, C4, nuke, cluster, grenade, sonic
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

| Check | v0.7.1 | v0.8.0 |
| --- | --- | --- |
| Full collapse, worst frame | 27.6 ms | 26.4 to 37.5 ms |
| Full collapse, p95 / mean | 7.4 / 7.0 ms | 7.1 / 6.9 ms |
| Whole map busy, worst / p95 | 18.1 / 6.9 ms | 23.3 to 31.6 / 6.9 ms |
| 12 m blast, damage code | 100.5 ms | 49.2 ms |
| Nuke, worst frame / worst stage | none | 35 to 87 ms / 5.7 ms |
| Debris script, worst frame | not measured | 4.6 to 6.7 ms |

These numbers come from a shared headless Linux VM with no GPU, so the worst
frame moves a lot between runs (the same collapse measured 26.4 to 37.5 ms).
The single worst frame depends on how much comes down at once. One heavy
collapse (about 3,000 cells in one fall) can hit a 63 to 114 ms frame in a bad
run; p95, mean and the typical worst frame match v0.7.1.

The nuke is a new weapon, so there is no old number. Its 17 damage stages stay
under 7 ms each. The first frame of the blast (fireball, shockwave, light and
the first rubble) took 35 to 87 ms in these runs; the smoke and the ground
layers build a few frames later. On this VM much of the tail is physics: 200
convex bodies make several physics steps when a frame runs long. Watch the
real frame time on your card before you judge it.

The new rubble uses convex shapes from the cells, so there are fewer physics
bodies than before and the frames are faster. If your frame rate is low, pick
MEDIUM or LOW in the Esc menu.
