Voxel Destruction v0.19.0.

This update adds burning rubble and hot glass, tightens the end of a rubble
pile, and adds a REFLECTIONS switch so the Android port can turn off reflected
surfaces. The city, the look, the controls, the nine weapons and the map
layout are the same as v0.18.0.

- **Reflections switch (Android port and desktop).** The pause panel GRAPHICS
  row now has a REFLECTIONS switch. It is on by default on desktop and off by
  default on Android or any mobile build. When it is off, the game turns off
  screen-space reflections and the sky reflected light, so the wet road, glass
  and metal lose their mirror sheen. The choice is saved in the settings file
  and comes back after a restart.
- **Fire heat cracks and shatters glass.** Fire heat now warms glass panes.
  A pane cracks first, then shatters into normal glass shards. Up to 4 panes
  break in one fire pulse, so fire can open a window and leave a hole.
- **Burning rubble starts new fires.** A burning loose wood piece that lands
  or merges into the heap starts one small fire (0.9 m) on what is under it,
  so a burning chunk can carry fire across the road.
- **Pile tail and player feet.** Small chips settle sooner. A wedged piece is
  held where it lies after 4 quiet support misses instead of 8. After a heavy
  collapse fills the field, big settled pieces also merge into the heap, so
  the pile ends with no loose bodies left; a light field still keeps a lone
  big slab as a real, asleep body. A heavy landing no longer carves the road
  under the standing player's feet.
- **New gate.** `tools/p419_field_test.gd` checks the pile settle, hot glass,
  burning rubble spread and the REFLECTIONS switch. Run all gates with
  `tools/p419_gates.sh`.

**Limits, stated plainly.** All checks for this update ran headless on a
shared virtual machine: there was no real GPU test, nobody judged the look on
a screen, no sound was heard, no Android device or Android build was run, and
the Windows exe was not launched on Windows here. The new GRAPHICS switch was
checked through the saved setting, the lighting code and the HUD sync, not on
a screen. The full-house pile gate is still flaky on a slow host; in the final
run it passed 3 of 3. Known limits: the heap still holds one box per piece,
and a whole house falling at once still takes about 9-13 s to be fully still.
Check the look of the REFLECTIONS switch on and off, the burning rubble and
the hot glass on your own machine. Gate numbers are in README.md under
"Piece 19 closeout: hot glass, burning rubble and the Reflections option".
