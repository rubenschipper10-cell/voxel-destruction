Voxel Destruction v0.15.0.

- Rubble is broken chunks, not blocks. Each broken cell turns into three or
  four small pieces with their own random turn, their own small scale and one
  of three shapes: a chunky chip, a flat shard or a long splinter. Glass comes
  off in shards and wood in splinters. The rubble physics, the heap colliders
  and the collapse behave as before.
- Every surface now has a material texture, built in code with no art files:
  light grey concrete with grain, darker patches and pores; a real brick bond
  with mortar lines; wood grain along one axis; brushed metal; a coarse road.
  The face of a fresh break is darker and dirtier, and grime still collects
  near the ground. The material colours are unchanged.
- Blasts flash white for an instant, then the fireball cools white to orange
  to grey instead of switching off. The big blasts add a tight plume that
  climbs and drifts, the dust ring runs out along the ground, and the sparks,
  grit and embers are still there. Every count follows the graphics preset.
- Moving rubble leaves a short dust trail, a landing puffs dust in proportion
  to its speed and mass, and a collapse leaves fine grit hanging that settles
  over a second or two.
- The lighting, the shadows, the colour grade and the haze are unchanged. The
  SHAKE slider behaves as before.
- New headless check: `tools/rubble_test.gd`. It proves that one broken cell
  gives several small pieces with random rotations and scales, and that the
  piece count stays under the hard cap.
