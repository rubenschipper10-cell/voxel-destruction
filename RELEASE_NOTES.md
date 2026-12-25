Voxel Destruction v0.18.0.

This update deepens destruction physics and material reactions. Buildings now
come down as buildings, tall walls tip and fold, big blasts and fire weaken
the structure around them, and the rubble pile holds up when a whole house
falls at once. The city, the look, the controls, the nine weapons and the map
layout are the same as v0.17.0.

- **Whole-building collapse.** A building cut at its base now comes down as a
  building, floor by floor. Top floors sag, then drop, and the floor above
  drops onto the one below (pancake) instead of every piece leaving in one
  frame. Framed buildings fall in staged waves, and the collapse support frame
  and body count stay in their old limits.
- **Tipping and folding.** Tall thin walls and columns now lean far past the
  old small angle, pivot at the base, tip over and fall flat. A tall piece
  keeps turning after it lets go and hits what it lands on.
- **Stress from nearby hits.** A big blast puts load on the solid cells around
  it even when it does not touch them. Brick, wood and glass take more than
  concrete; framed concrete and metal take little. A later hit drops more than
  the hole it makes. Fire heat does the same at a slow rate, so a burning
  floor sags and drops sooner.
- **Stronger fire weakening.** Black char now marks wood as cracked, so burnt
  wood breaks sooner under its own fire and under load, and the fire heat
  pulse loads the standing walls and floors around a fire. In the reaction
  gate the fire now weakens 56-87 distinct cells (5 before) and 6 of 6 burnt
  wood cells count as weak breaks (2 before). The gate itself now counts each
  weakened cell once and waits for at least 6 weak breaks, because the old
  stop at the first weak break only measured the first 2 cells that burnt out.
  A seeded house fire still reaches 3 floors and 4 rooms and burns out 29% of
  the wood in the fire gate. Brown char (stage 1) was tried as a weakening
  stage too, but it dropped the ground floor before the fire could climb, so
  stage 1 stays a look-only stage.
- **Pile holds when a whole building falls at once.** The static rubble heap
  used to stop taking collision after 5,000 cells or 420 boxes and stop
  merging after that, so a full house cut (about 8,200 cells) left 400 groups
  queued and 100+ bodies still moving 8 s later, and some 360 of 1,340 pieces
  were dropped instead of settling. The caps are now 16,000 cells and 1,600
  boxes, a piece pinned high in a pile is frozen and merged where it lies
  instead of being deleted, and the upper rubble now lands on the real heap.
  A full house cut at once now empties the queue by 8-10 s and is fully still
  (0 moving, 0-2 live bodies) by 11-13 s, with 1,170-1,274 heap boxes holding
  the pile. Fire, blast and rubble counters are unchanged.
- **Barrel fix.** A loose gas barrel that came to rest at exactly fuse 2.00
  could settle into the heap before its fuse check fired, so it vanished
  without exploding after a reset. A resting loose barrel now always explodes
  and never merges into the heap.
- **Walk under a fallen slab.** A settled slab bridging two piers keeps its
  headroom: the heap is one box per piece, so the player capsule (1.8 m tall)
  stands and passes under a slab resting 2.5 m above the road. The new gate
  checks headroom, a solid roof above the gap and the capsule under it.
- **Debris feel.** A heavy piece landing crushes light rubble near it. A heavy
  slab that lands on a car, fence or other street prop flattens it. Small chips
  slide and roll less than big slabs, and a pile settles sooner with weight on
  top and no sinking. When the whole house falls next to the player at 2.4 m,
  the player stays on the road (shoved 0.2-0.4 m), the capsule stays clear
  and a clear standing spot remains within 4 m.
- **Deeper material reactions.** Each material reads differently under the
  same hit and in a collapse. Brick and glass break into more, smaller pieces;
  concrete drops bigger slabs; framed concrete holds longest; wood burns and
  splits; glass shatters; metal dents, bends, tears and bites a smaller hole.
  Falling pieces break more lower walls on the way down, and collapse dust and
  rubble spread wider.
- **New gate lines.** `tools/p418_collapse_test.gd` checks the collapse chain,
  blast stress, tip-over, heavy-on-light crush, prop flatten, fire strain, the
  duck-under bridge and the full-house pile next to the player. The fire case
  in `tools/p413_reactions_test.gd` waits for a real sample of weak breaks.
  Run all gates with `tools/p418_gates.sh`.

**Limits, stated plainly.** All checks for this update ran headless on a
shared virtual machine: there was no real GPU test, nobody judged the look on
a screen, no sound was heard, and the Windows exe was not launched on Windows
here. The budget is headless CPU frame time, and it moves a lot between runs.
Known limits remain: fast debris can still overlap, pending spawn hitches
remain, the heap still holds one box per piece, and a whole house falling at
once takes 11-13 s to be fully still. The collapse and physics numbers from
the gate run and the retry logs are in README.md under "Piece 18 closeout:
fire weakening, full-building pile and duck-under". Check the look of the
collapse, the fire and the pile in motion, and the frame rate, on your own
machine.
