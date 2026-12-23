Voxel Destruction v0.16.0.

- Jolt Physics. Every body in the game now runs on Jolt Physics: the player,
  props and rubble. Falling slabs use Jolt convex hulls.
- Material reactions and ordered collapse. A hit breaks each material its own
  way. Concrete and brick keep rebar that holds broken cells for 0.14 to 0.20 s
  before they drop; wood snaps at the middle along the grain; a bent metal
  panel splits and gets a hinge kick; glass drops as one short 120 ms batch;
  road rims crack and drop after a short delay. The support check drops
  columns with air below and thin beams with both ends open. Barrel rows, cars,
  pipes and fires can set off a short ordered chain near a blast, at most 8
  events; a 1.4 m wall blocks it. Cracks grow in stages, the nuke and tunnel
  crater keep a 0.80 m floor, and rebar holds are capped.
- Effects rework. Blasts have layered fire: a short white flash, a fireball of
  many small shaded pieces that cool white to orange to dark red in 0.4 to
  0.8 s, fewer and bigger smoke puffs with a depth fade, sparks, glowing
  debris, a dust ring, grit and a heat shimmer. Hammer hits leave a thin broken
  arc and wall chips. Landings puff dust by speed and mass, breaks flash and
  throw shards, props react, fire gets plumes and edge licks, and the air has
  light ambient motes. Blast fill stays under budget at every preset.
- Damage looks. Fresh break faces show the raw inner material. Concrete,
  brick, wood, metal, glass and road get cracks, soot, dust and fire char on
  the real voxel and rubble cells. Props and loose rubble carry their own soot,
  dent, char and glass marks.
- Glass, metal and smoke fixes. Loose glass is calmer and no longer reads as
  white speckle, loose metal reads as dark bronze, and the hammer mark is a
  thin broken arc instead of a solid ring. Metal strips hinge with spread, the
  heap clears glass for the nearest 64 pieces, smoke fades near the camera,
  nuke smoke is cut late at high view, and the metal tone is set.
- Speed and limits, stated plainly. The new benches beat the v0.15.0
  release-note numbers on the 12 m blast p95 and the nuke, but those old
  numbers are not a same-session pair. In a same-session 5-run check against a
  frozen v0.15.0 baseline tree, collapse got slightly lighter, while the blast
  got heavier on the worst frame with equal p95. This release makes no overall
  speedup claim. No real GPU test yet (stills and clips use software Vulkan);
  fast debris can still overlap; pending spawn hitches remain; smoke is still
  cards; the glass heap clears only the nearest 64 pieces; and the Windows exe
  was not launched on Windows here.

Source is on main at this tag.
