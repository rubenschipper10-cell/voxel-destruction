# Voxel Destruction — v0.15.0

A first-person voxel city that you can take apart. The city is four blocks on
128 m by 128 m, with a grid of streets. The city, the props and most sounds are
made from code. The blast sound uses two public-domain recordings from
Wikimedia Commons.

Engine: **Godot 4.8-stable** (pinned). Language: GDScript. Renderer: Forward+
(Vulkan).

## Download and play

One file:
[VoxelDestruction.exe](https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/VoxelDestruction.exe)
(about 105 MB). Double-click it. The game data is inside the exe, so nothing needs
to be unpacked.

Windows may show "Windows protected your PC". Click **More info**, then
**Run anyway**. The exe has no signature.

Full start guide: [HOW-TO-PLAY.md](HOW-TO-PLAY.md).

## New in v0.15.0

- **Rubble is broken chunks, not blocks.** Every cell that breaks turns into
  three or four small pieces. Each piece has its own random turn, its own small
  random scale and one of three shapes: a chunky chip, a flat shard or a long
  splinter. Glass comes off in shards and wood in splinters. The physics is
  unchanged: one cheap convex body still carries the whole piece, and the small
  chunks are the picture. A body stops at 96 pieces, and drops to two a cell
  when more than 140 bodies are live, so a nuke cannot blow up the frame.
- **Surfaces have real material, made in code.** One small texture per material,
  shared by the whole city and tiled at 1 m: light grey concrete with fine
  grain, darker patches and pores; a real brick bond with light mortar lines;
  wood grain along one axis; brushed metal with fine streaks; a coarse road. No
  art files. The face of a fresh break is darker and dirtier, and grime still
  collects near the ground. The material colours are the same, so the city
  still reads the way it did.
- **Blasts read in layers.** A very short white flash, then a fireball that
  cools white to orange to grey instead of switching off, then the smoke bank
  and, on the big blasts, a tight plume that climbs, grows and drifts. The dust
  ring, the sparks, the grit and the embers are still there. Every count still
  follows the LOW, MEDIUM, HIGH and ULTRA preset.
- **Rubble throws dust.** A piece that flies leaves a short dust trail, a
  landing puffs dust in proportion to its speed and mass, and a collapse leaves
  fine grit hanging in the air that sinks over a second or two.
- **A new check.** `tools/rubble_test.gd` proves that one broken cell gives
  several small pieces, each with a random rotation and a random scale, and
  that the piece count stays under the hard cap.

## New in v0.14.0

- **The city is four times bigger.** The old 64 m block stays in the north-west
  corner. Three new blocks add 12 buildings, street lights, crates and gas
  barrels over 128 m by 128 m. Two new streets divide the four blocks.
- **Flying mode.** Press V to fly. Space goes up, Ctrl goes down, Shift is fast,
  and V again lands. The move keys follow the camera, so you can look up and
  fly over the roofs. The body has no collision while flying, so you can pass
  through walls. The HUD shows the fly controls.

## The nine weapons in v0.15.0

Every weapon now has its own damage shape, reach, speed and power. These are
the numbers in the code (`scripts/weapon/weapon_system.gd`) and the result of
one smoke run on the same test wall. One cell is 0.5 m.

| Key | Weapon | Damage shape | Reach and depth | Speed and timing | Power |
| --- | --- | --- | --- | --- | --- |
| 1 | Hammer | Small focused cone at the contact point, five thin cracks running out. No blast, no fire. | 2.9 m reach; 0.70 m deep on the first hit, +0.25 m per hit on the same spot, 1.50 m maximum | 0.36 s per swing | A small bite; the third hit on one spot breaks the piece behind it loose. |
| 2 | Rocket | A narrow punch into the face, then a 2.6 m blast 1.15 m behind it, so the far side breaks outward. Smoke trail. | 42 m/s, 7 s flight; 18 m shake range | 0.95 s between shots; F reloads in 1.1 s | 228 cells in the test; a 6 m wide hole through a wall. |
| 3 | C4 | Flat, wide panel cut along the surface: 3.2 m across, only 0.55 m deep. | Sticks anywhere within 6 m; falls and sticks again if the wall goes | 0.22 s between charges; G blows all of them in one frame | 214 cells for three charges; walls fall as panels. |
| 4 | Nuke | Staged: a hard crush in the middle, then eight rings out to 13.5 m, then heat fires in rings to 13 m. | 120 m aim range; 60 m shake range | 17 stages over about 1.5 s; 3 shells, 8 s reload | About 2,900 cells and a burning block. |
| 5 | Sonic | One tight line of force 0.55 m wide, plus a 2.6 m crack band where it hits. Glass shatters up to 5 m off the line. | 26 m; the line drills through what it meets | 3.5 s recharge | 108 cells; a band, not a crater. |
| 6 | Cluster | Opens in the air about 8 m up, then 12 bomblets spread over the street, each with a 1.3 m blast. | Burst 1.25 s after launch; bomblets spread 5.5 to 10.5 m/s | 3 shells, 5 s reload | 271 cells over a wide pattern, not one hole. |
| 7 | Grenade | Bounces, then a 2.1 m blast with ten fast shrapnel lines that cut 4.2 m through thin walls and glass. | Thrown at 22 m/s | 1.8 s fuse, or early on a hard hit; 6 grenades, 9 s reload | 75 cells plus cuts well past the fireball. |

### The two new weapons

These two are not another blast with a different size. Each makes a kind of
destruction the old seven could not do.

| Key | Weapon | What it does | Numbers |
| --- | --- | --- | --- |
| 8 | Singularity | A slow violet orb that sticks where it lands. It then pulls instead of pushing: loose debris, props and light pieces are dragged inward for 1.5 s, the walls peel toward it and cracks run outward as cells are sucked away. It ends with an inward crump, a small flash and a tight pile, then a short pressure pulse that flattens what is left. The pull also adds load to the support map, so a heavy steel frame bends and falls. No fire. Dark, quiet and heavy. | 18 m/s, 25 m flight; 12 m pull radius; 3.2 m crush and 4.3 m pulse; 2 charges, 6 s reload after both |
| 9 | Tunnel Torpedo | A fast round that levels out on the ground or a floor and bores 7 m under the surface at 11 m/s, leaving a 1.7 m open tunnel. It trails dust, rumbles, and makes thin cracks with dust above it as it passes. At the end it blows a 4.4 m chamber and cuts a 13 x 13 x 2.4 m pit, so a building over it loses its ground and falls in. Two rounds can go back to back for a longer tunnel. | 46 m/s on the way in; 2 rounds, 7 s reload after both |

One smoke run on the same headless VM: the Singularity removed 640 cells,
made 241 debris pieces and pulled 101 loose bodies inward, with 17 of them
measured closer to the well (the smoke seeds 16 loose cells so the pull check
has bodies). Its worst frame was 13.79 ms and its p95 was 7.14 ms. The pull adds load to the support map: a heavy steel frame with 240
metal cells loses 120; 44 of its remaining metal cells carry the pull strain,
and the frame falls. The torpedo cut 62 cells through a
wall in its weapon test. Fired under the wooden house it dropped 1,264 cells,
the column at the house centre fell from 5.2 m to 0.0 m, the tunnel mouth,
tunnel and chamber stayed open and no cell hung over the hole. The support cut
under the house runs in six thin slices over 0.6 s, and a quiet second pass at
1.3 s clears the pit rim, so the building still loses its ground at once but
the support pass does not stall. Over three under-house runs the worst frame
was 48.0, 46.6 and 48.3 ms (p95 18.5, 16.7 and 16.7 ms), down from 79 to
135 ms; the final release smoke was 44.67 ms worst and 16.67 ms p95. The
remaining spike is the debris landing, not the support pass. The under-house
gate is 50 ms worst and 40 ms p95; the wall shot keeps its 160 ms
gate. The smoke gates are 12 bodies pulled and 8 pulled inward.

Recoil is separate from screen shake, so a shot still kicks the aim at SHAKE 0.
The rocket, C4, nuke and grenade have a muzzle flash, a light and their own
sound; the rocket and the cluster shell leave a dust trail.

### Screen shake numbers

The slider is in the Esc panel (0 to 100, default 25, saved in
`user://settings.cfg`). The camera offset and the rotation below are for one
source at point blank. Distance falls off with a cubic curve and stops at 18 m
(60 m for the nuke); the rotation is capped at 0.69 degrees.

| SHAKE | Hammer | Rocket | C4 | Nuke | Camera at a full stack |
| --- | --- | --- | --- | --- | --- |
| 0 | 0.0 cm, 0.00° | 0.0 cm, 0.00° | 0.0 cm, 0.00° | 0.0 cm, 0.00° | exactly zero |
| 25 | 1.4 cm, 0.05° | 3.4 cm, 0.13° | 4.8 cm, 0.18° | 7.2 cm, 0.27° | 11.3 cm, 0.69° |
| 100 | 5.5 cm, 0.21° | 13.6 cm, 0.52° | 19.0 cm, 0.69° | 28.8 cm, 0.69° | 45.0 cm, 0.69° |

A full stack means several blasts adding up to the trauma cap. The shake fades
in about 0.2 s (decay 7 per second). The old default at 25 could move the
camera about 30 cm; the new one is 7 cm for a nuke.

## What is in the game (v0.15.0)

The materials, the grade and the good sounds are the same as v0.9.0, and the
blast look is untouched. The city is now four blocks over 128 m and has fly
mode; the lighting reaches the new blocks. This release reworks how
destruction feels and how its sound ends; the list below is the game as it
stands.

- **Screen shake is back, calm by default.** Blasts, hammer hits, heavy
  landings and the nuke all shake the view, scaled by power and distance with a
  hard cap. The **SHAKE** slider in the Esc panel goes from 0 to 100 and the
  default is 25: a soft kick, not a lurch. At 0 the camera does not move, ever.
  Recoil is separate, so a weapon still fires at 0.
- **The orbital laser is gone**, key, beam and all.
- **Each weapon leaves a different mess.** The hammer digs a deep focused
  hole, the rocket blows a wall out from behind, C4 cuts a flat panel, the nuke
  crushes then waves then burns, the sonic gun cuts a line and a band, the
  cluster bomb opens above the street, and the grenade cuts with shrapnel. The
  corner shows every weapon with its key, state and ammo. The nine slots fit at
  1280 and 2560 wide, at LOW and ULTRA; keys 8 and 9 stay readable.
- **Two new kinds of destruction.** Key 8, the Singularity, is the opposite of
  a blast: a slow orb sticks, then pulls loose debris, props and light pieces
  inward for 1.5 s, peels the walls in, spreads cracks, crumps inward and ends
  with a short flattening pulse. It is dark, quiet and heavy. Key 9, the Tunnel
  Torpedo, bores 7 m under the surface and leaves a 1.7 m open tunnel, with a
  dust trail, a rumble and cracks above, then blows a chamber and a wide pit at
  the end. A building over the pit loses its ground and falls in.
- **Real rubble physics.** Every piece is one rigid body with a convex shape
  made from its own cells, a mass from its material and volume, and its own
  friction and bounce. Pieces hit each other, tip, roll and stack. The body
  draws as a pile of small chunks, so a broken wall no longer falls in cubes.
- **Material on every face.** Concrete, brick, wood, glass, metal and asphalt
  each have their own texture, built in code at load and tiled over the faces.
  A fresh break shows darker, dirtier stone.
- **A blast builds in layers.** A one-frame white flash, a fireball that cools
  white to orange to grey, a rising smoke bank with a plume on the big charges,
  a dust ring along the ground and sparks. A landing piece puffs dust by its
  speed and mass, and a collapse leaves a fine haze that settles.
- **Cracks stay after a hit.** A blast or a cut leaves a cracked rim. The rim
  looks darker, a second blast or hammer hit on the same spot bites deeper,
  and badly cracked concrete or wood carries less span. RESET MAP clears every
  crack.
- **Weak points.** A hard landing breaks a piece by its material: concrete
  into a few flat slabs, wood into long splinters along the grain, glass into
  many small shards that scatter.
- **A heavy landing breaks the map.** A big slab that lands on a beam knocks
  the cells around it loose.
- **Support is a span, not a column.** A floor with its middle gone hangs on
  its edges, bends under the weight above it and breaks from the middle out.
  A diagonal only or a thin single bridge lets go.
- **Rubble rests.** Small pieces that stop merge into one still heap mesh and
  a coarse collider, so the heap stays visible, holds new rubble and costs
  little physics.
- **Reworked blasts.** The fire is dozens of small shaded pieces that churn
  and erode at the rims, and every piece cools white to yellow to deep orange
  to dark red inside 0.4 to 0.8 s. A hard orange-white light spikes on the
  street, the walls and the props, the fire blooms, and a close blast blows
  the picture out for a blink and dips the exposure. Smoke is fewer, bigger
  noise-eroded puffs with a depth fade that roll as they rise, dark and warm
  at the base and thinner with height; the nuke stem and cap curl inward as
  they climb. Sparks fly out fast and fall, glowing debris chunks trail dust
  and cool, and every blast has a fast dust ring and grit. Rocket-sized blasts
  and up also get a heat shimmer. Each weapon keeps its own size and colour.
- **Destruction is immediate.** A cut fails the cells above it in the same
  frame: no sag timer, no lean hold and no queue delay. The support graph
  still decides what fails from load, span and bending, and the fall grows
  from the part that actually let go.
- **Weight and throw.** A loose piece gets blast velocity that scales with the
  charge (a nuke throws much further than a grenade), spin, material mass,
  friction and bounce. Falling slabs and beams break the floor they land on,
  and the new hole feeds the support map.
- **Fast contact.** Pieces settle and sleep quickly, stack and merge into
  still heaps. No slow sinking, no jitter and no odd mid-air rest.
- **Landing reactions.** Dust puffs on heavy landings, sparks when metal hits
  metal or stone, small ricochets and a short grit kick. They only fire above
  a real impact energy and are capped per frame.
- **The debris sound stops.** One-shot material impacts with a random pitch
  and volume from the impact energy, a hard cap of ten debris voices that
  kills the oldest, and a 0.35 s fade 0.9 s after the last impact. The
  explosion, weapon and ambience sounds are unchanged.
- **A frame budget.** The debris pass stops at 0.7 ms between body checks,
  landing effects are limited to one a frame and are skipped while the frame
  rate is under 50, the collapse pass gets eight releases and 2 ms, and a
  collider tile that took more than 3 ms backs off for ten frames. One
  particle build can still take longer than a frame, so the smoke test allows
  20 ms. The nuke damage still arrives in 17 small batches over about 1.5 s.
  The new pieces are written under the same budget, and drop to two a cell
  when the world already holds more than 140 live bodies.

Still here from v0.7.1: the fixed self-updater, RESET MAP, the city, the
props, fire that spreads through wood and the gas barrels that fly and blow.

If you run v0.7.0 or older, install this build by hand one time. The old
updater is the broken part, so it cannot replace itself.

## Controls

| Input | Action |
| --- | --- |
| W A S D | walk |
| Shift | run |
| Space | jump; in fly mode, go up |
| Ctrl | in fly mode, go down |
| V | fly mode on / off |
| Mouse | look |
| 1 to 9 | pick a weapon |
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
python tools/publish.py 0.15.0
```

The script needs a GitHub token in `GH_TOKEN`. It asks for one when the
variable is empty.

Headless checks:

```bash
godot --headless --path . --script res://tools/smoke_test.gd
godot --headless --path . --script res://tools/rubble_test.gd
godot --headless --path . --script res://tools/destruction_test.gd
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
scripts/weapon/         weapons, projectile, C4, nuke, cluster, grenade, sonic, singularity, torpedo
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

### Blast cost in v0.9.0

The blasts are more detailed but cheaper in transparent fill. Puff fill is the
number of soft fire, smoke and dust quads times their area, counted by the same
bench on both versions, whole blast including the nuke cloud. It does not count
the two one-shot sheets each blast has (the shockwave warp and the ground glow)
because they cover the screen once rather than stacking pieces:

| Blast | v0.8.0 fill / quads | v0.9.0 fill / quads | Budget |
| --- | --- | --- | --- |
| Rocket | 497 m² / 68 | 343 m² / 69 | 450 m² |
| C4 | 1263 m² / 83 | 606 m² / 85 | 900 m² |
| Tanker | 2975 m² / 118 | 1369 m² / 115 | 1800 m² |
| Nuke | 5458 m² / 252 | 2932 m² / 235 | 3200 m² |

Worst frame in the same 2.6 s bench: rocket 45.6 to 12.2–20.4 ms, C4 18.3 to
10.1–20.1 ms, tanker 7.2 to 6.9–24.8 ms, nuke 6.9 to 12.4–34.1 ms. p95 and
mean stay at 6.9 to 7.3 ms for all four. The worst frame on this VM swings a
lot between runs (one nuke smoke run hit 56.8 ms), so read p95 and mean as the
real cost; the smoke test fails if the nuke goes over its puff budget.

These numbers come from a shared headless Linux VM with no GPU, so the worst
frame moves a lot between runs (the same collapse measured 26.4 to 37.5 ms).
The single worst frame depends on how much comes down at once. One heavy
collapse (about 3,000 cells in one fall) can hit a 63 to 114 ms frame in a bad
run; p95, mean and the typical worst frame match v0.7.1.

The nuke is a new weapon, so there is no old number. Its 17 damage stages stay
at about 8 to 10 ms each with the crack rim, still inside the frame. The
rim colour work is spread over frames; the damage pass only marks the cracks. The first frame of the blast (fireball, shockwave, light and
the first rubble) took 35 to 87 ms in these runs; the smoke and the ground
layers build a few frames later. On this VM much of the tail is physics: 200
convex bodies make several physics steps when a frame runs long. Watch the
real frame time on your card before you judge it.

The new rubble uses convex shapes from the cells, so there are fewer physics
bodies than before and the frames are faster. If your frame rate is low, pick
MEDIUM or LOW in the Esc menu.

### Destruction cost in v0.10.0

One bench, `tools/destruction_bench.gd`, run on v0.9.0 and then on v0.10.0 on
the same headless VM. `first move` is from a cut to the first debris body with
velocity; 16.7 ms is one frame at 60 FPS. `silence` is from the last impact to
the debris layer going quiet.

| Check | v0.9.0 | v0.10.0 |
| --- | --- | --- |
| Cut to first move | 614 ms | **13 to 20 ms** |
| Last impact to silence | never (the old layer looped) | **1.25 s** |
| Tanker blast, worst / p95 | 41.4 / 6.90 ms | 19.3 / 6.90 ms |
| Nuke, worst / p95 | 125.3 / 51.0 ms | 93.2 / 27.5 ms |
| Nuke, mean | 14.6 ms | 10.0 ms |
| Full house collapse, worst / p95 | 26.2 / 6.94 ms | 64.0 / 7.14 ms |

The house p95 is 0.2 ms over v0.9.0, and one full-collapse run hit a 64 ms
frame at the end of the fall; the nuke and tanker are better. The worst frame
moves a lot between runs on this shared VM. Read p95 and mean as the cost and
the worst frame as a warning. The nuke packs 24 cells into each piece instead
of 12, which cut its body count and its p95 from 51 to 28 ms.

### The v0.15.0 look and the frame

The same two benches, with the new look and with it switched off (one block per
cell, no trails and no landing dust), on the same headless VM. The worst frame
moves a lot between runs, so both ends of the runs are shown.

| Check | New look | Old look |
| --- | --- | --- |
| 12 m blast, worst frame / p95 | 48.3 to 49.4 ms / 9.1 to 16.7 ms | 49.3 ms / 11.7 ms |
| 12 m blast, mean frame | 7.3 to 8.4 ms | 7.7 ms |
| Nuke, worst frame / p95 | 39.4 to 49.9 ms / 27.7 to 39.6 ms | 46.2 to 49.1 ms / 33.3 to 35.7 ms |
| Nuke, mean frame | 9.6 to 17.7 ms | 12.5 to 13.7 ms |
| Rubble spawn pass, worst | 2.2 to 9.7 ms (2 to 3 ms in most runs) | 1.9 ms |
| Textures, one time at load | 198 ms | 0 ms |

The single worst frame straddles 40 ms: it ran from 39 to 50 ms across runs,
with and without the new look. It is the carve of the first frame and the
physics of 260 live convex bodies, and this shared VM sometimes stops the
thread mid-frame. Read the p95 and the mean as the cost: the p95 on the nuke
ran 28 to 40 ms and on the 12 m blast 9 to 17 ms, and the new look moves it by
a few milliseconds at most. The spawn pass, which is what the pieces add,
stays at 2 to 3 ms in most runs; a piece transform costs 1.1 us and the 96
MultiMesh writes of one body measured 0.01 ms, so the rest of that spike is
the shared VM, not the pieces.
