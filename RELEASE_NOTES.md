Voxel Destruction v0.17.0.

This update adds slow motion, spreading fire, two new detailed buildings with
more street detail, real 3D models for all nine weapons, material reactions,
a destruction-physics and freeze-fix pass, a VFX rework and four bug fixes.
The city, the controls and the nine weapons work as before.

- **Slow motion.** Hold **Q** to slow the whole world, and let go to return to
  normal speed. The **Esc** menu has a **Slow motion** slider from 0.9x down
  to 0.1x; the default is 0.25x. A line at the top of the screen shows SLOW
  MOTION and the set speed while it is on, and sounds play deeper. Physics,
  falling walls, debris, fire, smoke, particles, shockwaves, weapon timers and
  weapon animations slow together. Pause, Esc, losing window focus, RESET MAP
  and stopping the game return the world to normal speed at once.
- **Spreading fire.** Fire now climbs up walls and beams, runs sideways through
  wood, jumps a one-cell gap to a close wall or prop, and is pushed by the wind
  toward the east-north-east. Wood, light fabric structures and fuel burn;
  asphalt can catch with a low flame; concrete, metal and glass do not burn and
  stop the spread. Cells that burn long enough char, weaken and break off, so a
  burning building can fall without another hit. A fire that reaches fuel
  barrels, cars, the tanker or a gas line sets them off and throws the fire
  further. A line at the top reads FIRE SPREADING when 20 or more cells burn.
  Each graphics preset caps the fire (56 / 96 / 128 / 160 cells and 6 / 10 /
  14 / 18 props), and one fire can burn up to 4 x cap cells before it runs
  out of fuel. A corner fire burns much more of a wooden house; the brick
  house block and the glass shop lose their wood fittings when fire reaches
  them, and a fence line can burn all the way. Flames have a bright hot core
  and orange tips, a thin smoke column bends with the wind, a few embers fly
  up, and char browns then turns black so you can see where it burned. When
  the fuel is gone the glow fades down over about 1.6 s. A preset change puts
  every fire out and clears its smoke and embers, and keeps the char; RESET
  MAP clears all fire and char.
- **New buildings and street detail.** The south-west frontage has a
  three-storey brick house block with framed windows, a front door, balconies
  with metal rails, two staircases, interior walls, wood furniture and a
  pitched roof with a chimney. Next to it is a two-storey concrete office and
  shop with a wide framed glass front, an open front door, framed windows, a
  staircase, interior walls, wood counters and shelves, roof plant and a flat
  roof with a parapet. Both are made of real cells, so glass shatters, walls
  break, wood burns and floors fall. The streets have more real detail: road
  dashes and zebra crossings, wall pipelines, utility poles with a cable,
  glass bus stops, concrete barriers, roof air-conditioning, wooden benches,
  bins, signs, pallets, planters, bollards, railings and grass. More props
  appear on MEDIUM, HIGH and ULTRA. The prop count per preset is 82 (LOW), 92
  (MEDIUM), 102 (HIGH) and 112 (ULTRA), with the same 14 fuel tanks on every
  preset and the same cell count.
- **Real 3D weapon models.** All nine first-person weapons have a new model
  made in Godot from simple parts, with no external art: a hammer with a steel
  head, wrapped handle and gloved hand; a rocket launcher with tube, grip,
  trigger guard, sight, rocket tip and drop-out magazine; a C4 brick with tape,
  timer, wires and a detonator in the other hand; a heavy nuke launcher with
  braces and a warhead; a sonic gun with stacked emitter rings; a cluster
  launcher with a multi-tube pod; a grenade with lever and pin; a singularity
  device with a glowing core and coils; and a tunnel torpedo with a drill tip
  and fins. They sway at idle, bob slightly when you walk, kick on fire and
  settle back. The rocket and cluster launchers play a short reload with the
  magazine or pod leaving and returning. C4 plays a place and press motion and
  the grenade plays a short throw. Slow motion slows the animations too, and
  reset, pause and switching weapon clear them. Weapon timing, ammo, recoil,
  screen shake, sounds, hits, the HUD and the controls behave as before.
  The static parts of each model are merged, so the nine models use 58 meshes
  instead of 153, and the settle after a shot is quicker.
- **Map and building polish.** The brick house block and the glass office and
  shop now have core columns and framed zones. Cut a core ground column and
  the whole building drops (88% of the house, 59% of the shop). Rooms get real
  furniture and the streets get tyre marks, drain grates, a kiosk, a low
  garden fence with a gate, a bike rack, hedges and litter. Prop counts are
  86 (LOW), 100 (MEDIUM), 114 (HIGH) and 128 (ULTRA), with the same 14 fuel
  tanks on every preset.
- **Destruction physics and debris.** The concrete support pass is cached, so
  collapses cost less: the house support pass drops from 47 ms to 17 ms and
  the office from 80 ms to 11 ms; the worst house collapse frame drops from
  46 ms to 30 ms and the office from 63 ms to 16 ms. Debris bodies are
  prewarmed, held wall pieces lean in small steps before they drop, fast spin
  is capped, a heavy piece that slams into a standing wall breaks it too, and
  piles settle and sleep.
- **Material reactions.** The same hit now reads by material: wood cracks long
  along the grain, brick runs ragged, concrete stays tight, glass fans wide
  and short, and metal bends then tears. Collapse holds scale by material.
  Broken rubble can break again into smaller pieces (two levels for concrete,
  brick, wood and asphalt; one for glass and metal). Fire climbs through
  cracks and open cells and weakens damaged wood sooner. Fences, gates,
  railings and bike racks fold and fall; hedges, litter and planters scatter;
  the kiosk breaks apart.
- **Freeze and reset fixes.** RESET MAP now rebuilds the spawn collision tiles
  at once and queues the rest, so the worst reset call drops from 140 ms to
  72 ms. Collision shapes no longer grow after a reset (18,423 back to 18,423
  every time instead of 21,611). The sonic gun scan covers only its line (138
  to 212 ms drops to 17 to 18 ms). Effect materials and shaders are built at
  load, not on the first shot or blast.
- **VFX rework.** Blasts have a brighter white flash, a warmer and larger
  fireball, a clear shockwave, a wider impact ring and a stronger scorch.
  Smoke and dust are soft billboards with a lit top, a darker belly and a
  ragged edge. Fire and smoke plumes climb and thin. Sparks, embers, trails,
  splinters and glass shards are larger and brighter. Particle counts, quads
  and fill budgets are not raised: the nuke fill and quad counts are identical
  at all four presets.
- **Bug fixes.** F reload on a partial magazine now refills all six magazine
  weapons instead of running the timer and leaving the ammo short. RESET MAP
  now clears the hammer same-spot streak, so the first hit on the fresh wall
  is a fresh first hit. The HUD fuel count no longer drops during a prop blast
  after gas barrels have already blown. After a reset, the debris hit timer is
  cleared, so a fresh slab breaks correctly instead of being ignored by a
  stale timing stamp.

**Limits, stated plainly.** All checks for this update ran headless on a
shared virtual machine: there was no real GPU test, nobody judged the look on
a screen, no sound was heard, and the Windows exe was not launched on Windows
here. The budget is headless CPU frame time, and it moves a lot between runs.
Known limits remain: fast debris can still overlap, pending spawn hitches
remain, smoke is still card billboards (with the new volume look), and the
glass heap clears only the nearest 64 pieces. The VFX before and after stills
use software rendering under all four presets. In the final gate run, 41 of
42 gates have a clean pass; the third smoke pass did not land because of
host-noise timing checks, while all deterministic checks passed. Check the
look of the buildings, fire, effects and weapon models, and listen to the
sounds, on your own machine. The detailed gate, budget and build numbers are
in README.md under "Next update Piece 6: final check and 0.17.0", "Piece 7:
fire polish", "Piece 12: destruction physics, debris stability and collapse
cost", "Piece 13: material reactions" and "Piece 14: VFX rework".

Source is on main at this tag.
