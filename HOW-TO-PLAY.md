# How to play Voxel Destruction

Version 0.18.0. You need Windows 10 or 11, 64-bit. The game is one file, about 105 MB.

The city is four blocks on 128 m by 128 m. The old block is in the north-west;
the new blocks are east and south.

## Step 1 - Download the one file

Download `VoxelDestruction.exe`:

<https://github.com/rubenschipper10-cell/voxel-destruction/releases/latest/download/VoxelDestruction.exe>

That one file is the whole game. The game data sits inside the file, so you do
not unpack anything. Windows saves downloads in the folder `Downloads`.

## Step 2 - Double-click `VoxelDestruction.exe`

The first start takes about 10 seconds. After that the game starts at once.

### If Windows shows "Windows protected your PC"

Click **More info**, then **Run anyway**. The program has no signature.
This warning is normal for a new game.

## Step 3 - Play

Next time, double-click the same file again. You can copy `VoxelDestruction.exe`
to any folder you like.

## Controls

| Input | Action |
| --- | --- |
| Mouse | look |
| W A S D | walk |
| Shift | run |
| Space | jump; in fly mode, go up |
| Ctrl | in fly mode, go down |
| V | fly mode on / off |
| 1 | Hammer |
| 2 | Rocket launcher |
| 3 | C4 |
| 4 | Nuke |
| 5 | Sonic gun |
| 6 | Cluster bomb |
| 7 | Grenade |
| 8 | Singularity |
| 9 | Tunnel Torpedo |
| Left click | use the active weapon |
| G | detonate all C4 charges |
| F | reload the rocket launcher |
| R | reset the map |
| Q | hold for slow motion; let go for normal speed |
| Esc | pause and free the mouse |
| Esc, then RESET MAP | put the whole map back |
| Esc, then GRAPHICS | preset, window mode, resolution, shake and slow motion |
| Esc, then UPDATES | check for updates |
| Click | play again |
| Alt+F4 | quit |

### Reset the map

Press **R**, or press Esc and click **RESET MAP**. Every cell comes back, all
debris, fire and char go, every prop stands where it started, the goal goes to 0 and
you go back to the start point. It takes under a second and the screen does not
reload.

### Goal

The corner shows how much of the city you have destroyed and how many fuel
tanks are left. Blow up every fuel tank, or take the whole city apart. The
percent counts only the parts that can come down, so 100% is possible.

### Map and buildings

The city layout, your start point and the nine weapons are the same as before.
The south-west frontage now has two new detailed buildings: a three-storey
brick house block with framed windows, a front door, balconies with metal
rails, two staircases, interior walls, wood furniture and a pitched concrete
roof with a chimney; and a two-storey concrete office / shop block with a
wide framed glass front, an open front door, framed windows, a staircase,
interior walls, wood counters and shelves, roof plant and a flat roof with a
parapet. Both are made of real cells, so glass shatters, walls break, wood
burns and floors fall when their supports go.

The streets have more real detail that can be destroyed too: road centre
dashes and zebra crossings, wall pipelines, utility poles with an overhead
cable, three bus stops with metal frames and glass panels, concrete road
barriers, roof air-conditioning and vent boxes, wooden benches, bins, street
signs, pallets, planters, bollards, railings, grass patches and air-conditioning
units. More props (benches, bins, signs, pallets, planters, bollards, railings,
AC units, crates) appear on MEDIUM, HIGH and ULTRA; LOW has the base set.
The prop count per preset is 82 (LOW), 92 (MEDIUM), 102 (HIGH) and 112
(ULTRA), with the same 14 fuel tanks on every preset and the same cell count.

### Weapon models (Next update Piece 5: weapon models)

The nine first-person weapons are no longer placeholder shapes. Each one is a
real model built in Godot from simple parts, with no external art:

- **Hammer:** wood handle with tape wraps, steel head with a face and claw, and
  a gloved hand on the grip.
- **Rocket launcher:** tube with steel rings, receiver, grip, trigger guard,
  sight with glass, a rocket tip in the muzzle and a magazine that drops out
  on reload.
- **C4:** three olive bricks with tape, a timer with a glass screen and red
  LED, wires, and a detonator with a press button in the other hand.
- **Nuke launcher:** fat tube with three braces, a warhead nose with a hazard
  band and red fuse, sight, two red lights, grips and hand.
- **Sonic gun:** body, rail, barrel and four stacked emitter rings that step
  outward, with a blue glowing mouth and cell.
- **Cluster launcher:** body, collar and a pod of eight tubes that drops and
  rolls on reload.
- **Grenade:** round green body with a metal band, cap, lever, pin and pin
  ring in a gloved hand.
- **Singularity:** barrel with three copper coils, a glowing violet core in
  the mouth, a glass tank with a violet glow inside, grip and hand.
- **Tunnel torpedo:** tube with two glowing orange bands, a steel drill cone
  and collar, four steel fins, a rear nozzle with exhaust glow, grips and
  hand.

The view models sway a little at idle, bob slightly when you walk, kick on
fire and settle back. The rocket launcher and cluster launcher play a short
reload with the magazine or pod leaving and returning. C4 plays a place and
press motion, and the grenade plays a short throw. Animations run on the game
clock, so slow motion slows them too. Reset, pause and a weapon switch clear
the animation and leave no stuck state. The weapon timing, ammo, recoil,
screen shake, sounds, hits and controls are exactly the same as before.

A headless test (`tools/weapon_model_test.gd`, gate `weapon_models`) checks
the models, named parts, materials, caps and animations. Nobody has seen the
new models on a screen here and no GPU test ran, so check the look and scale
in first person on your machine.

### Flying

Press **V** to fly. In fly mode, **Space** goes up, **Ctrl** goes down and
**Shift** is fast. The move keys follow where you look. Press **V** again to
land; gravity takes over. You pass through walls while flying, and the HUD
shows the fly controls.

### Graphics

Press Esc to pause. The GRAPHICS panel lets you pick a preset (LOW, MEDIUM,
HIGH, ULTRA), the window mode, the resolution, the SHAKE strength, the slow
motion speed and the REFLECTIONS switch. The choice is saved and comes back
the next time you start the game. MEDIUM is the default.

ULTRA and HIGH turn on bounce light and screen reflections. The REFLECTIONS
switch removes reflected surfaces: it turns off screen-space reflections and
the sky reflected light, so wet road, glass and metal lose their mirror sheen.
It is off by default on Android and on by default on desktop. If the game is
slow, turn REFLECTIONS off or pick MEDIUM or LOW.

### Destruction

Walls and floors need support. When a hit removes the support, the part above
fails at once and falls as slabs that keep the shape they broke off with.

A hit leaves a cracked rim around the hole. The cracks look darker. A second
hit on the same spot breaks deeper, and badly cracked concrete or wood can
give way under its own weight. Cracks clear when you reset the map.

When rubble comes to rest, it becomes a solid heap. New pieces land on the
heap instead of falling through it. Once a collapse has filled the field with
bodies, every settled piece joins the heap, so the pile ends with no loose
bodies left. A light field keeps a lone big piece as a real body.

Small chips settle sooner than large slabs, so the tail of a pile stops
sooner. A heavy piece landing right at the player's feet does not open the
road under them.

Rubble breaks again when it lands hard. A piece that stops lies flat and stays
put, so heaps stack. Concrete falls fast and thuds. Wood tumbles and slides.
Glass breaks into many small shards. Wood burns and spreads fire. Gas barrels
fly away and blow up. Burning loose wood keeps burning after it lands and
starts a small fire on the wood, roof or road under it. Fire heat cracks glass
first and then shatters the pane into shards, so a window next to a fire can
break on its own.

Each material gives way in its own way. Rebar holds broken concrete and brick
for a moment before it drops. Thin wood snaps at the middle along the grain.
A bent metal panel splits and hinges. Glass falls in one short batch, and the
road rim cracks and drops after a short delay. Nearby gas barrels, cars, pipes
and fires can set each other off in a short chain.

### The nine weapons

1. **Hammer** - a short, heavy swing with a 0.36 s rhythm. It digs 0.70 m in
   at the point of contact, throws five cracks out, and each hit on the same
   spot goes 0.25 m deeper (1.50 m maximum). The third hit breaks the piece
   behind it loose. No blast and no fire. It can shake the view.
2. **Rocket launcher** - a fast round at 42 m/s with a smoke trail. It punches
   a narrow hole in the face, then blows 1.15 m behind it, so the far side of a
   wall breaks outward. Six rockets, 0.95 s between shots. Press F to reload.
3. **C4** - stick up to eight charges on any surface. Each charge blinks red
   and has a wire. Press G to blow them all at once. The cut is flat and wide:
   3.2 m across and only 0.55 m deep, so a wall falls as a panel.
4. **Nuke** - three shells. It crushes the middle, sends a wave out to 13.5 m
   over about 1.5 s, then starts fires in rings out to 13 m, under a mushroom
   cloud. Reload is 8 s. Stand back.
5. **Sonic gun** - a tight line of force, 0.55 m wide and 26 m long, with a
   2.6 m crack band where it lands. It shatters glass up to 5 m off the line
   and pushes loose pieces. Recharge is 3.5 s.
6. **Cluster bomb** - the shell climbs and opens in the air about 8 m up,
   then twelve bomblets spread over the street, each with its own small blast.
   Three shells, 5 s reload.
7. **Grenade** - throw it, it bounces off walls, and it blows after 1.8 s or on
   a hard hit. The blast is small, but ten fast shrapnel lines cut 4.2 m
   through thin walls and glass. Six grenades.
8. **Singularity** - a slow violet orb that sticks where it lands, up to 25 m
   away. It pulls instead of pushing: for 1.5 s, loose debris, props and light
   pieces are dragged inward, walls peel toward it and cracks run outward. It
   ends with an inward crump, a small flash and a tight pile, then a short
   pressure pulse that flattens what is left. No fire. Two charges, 6 s reload
   after both; two can go back to back.
9. **Tunnel Torpedo** - a fast round that bores into the ground or a floor and
   runs 7 m under the surface at 11 m/s, leaving an open 1.7 m tunnel. It
   trails dust, rumbles and cracks the ground above it. At the end it blows a
   chamber and cuts a wide pit; a building over the pit loses its ground and
   falls in. Two rounds, 7 s reload after both; two tunnels in a row join up.

The bottom right of the screen shows every weapon with its key and ammo. The
active weapon, its name, its state (ready, reloading, charges, depth on the
hammer) and its cooldown bar sit above that list.

### Fire (Next update Piece 3: spreading fire)

Fire starts from the weapons you already have: a rocket, C4, grenade, cluster
bomb, nuke fire ring or a burning fuel barrel lights wood where it lands. No
new key is needed. Aim at a wooden wall, fence, crate, table, chair, car or
fuel barrel to start one.

A fire climbs up walls and beams, runs sideways through wood and light props,
and jumps a one-cell air gap to a close wall or prop. Wind pushes every new
spread toward the east-north-east, so a fire leans and grows faster downwind.
Wood, fabric-covered light structures and fuel burn; asphalt can catch with a
low flame; concrete, metal and glass do not burn and stop a cell-to-cell
spread. A fire that reaches fuel barrels, cars, the tanker or a gas line sets
them off fast and loud and throws the fire further.

Burning rubble that lands on wood or road starts a new fire there. The heat
pulse from a strong fire also cracks glass panes near it and then shatters
them into glass shards. Glass does not burn, but it does not stop the heat
from breaking it.

Cells that burn long enough char, weaken and break off on their own, so a
burning house can drop its wall and roof without any weapon. Wood first turns
brown, then black, so you can see where the fire has been. Burning spots have
a bright yellow-white core inside an orange flame, a thin smoke column above
that bends with the wind, a few rising embers and a warm glow on nearby
surfaces and walls. Ash and ruins stay after the fire. Char stays until you
reset the map.

If the fire gets big (20 or more burning cells), a line at the top of the
screen reads FIRE SPREADING and shows the number of burning cells. It hides
when the fire is out or the map is reset.

Fire is capped per graphics preset so it cannot tank the frame rate: at most
56 (LOW), 96 (MEDIUM), 128 (HIGH) or 160 (ULTRA) burning or waiting cells at
once, and 6, 10, 14 or 18 burning props. One fire can burn up to 4 x the cap
before it runs out of fuel, so a wooden house can burn down in one fire. Extra
cells wait in a short queue and light only when a slot frees up. When the fuel
is gone the glow fades down over about 1.6 s. Changing the preset puts every
live fire out and clears its flames, smoke and embers, and keeps the char;
RESET MAP puts out every fire and clears all char, smoke and embers.

Fire is checked by `tools/fire_test.gd` and `tools/spreading_fire_test.gd`
(gate `spreading_fire`), which cover spread up a wall, across a gap, through a
fuel barrel, char and self-collapse, the cap, reset, preset change, wind,
slow motion, bigger burns on the old wooden house, the brick house block and
the glass shop, a full fence line burn, the fire look state and clean
reset/preset clears. Burning rubble starting a fire, and fire heat cracking
and shattering glass, are checked by `tools/p419_field_test.gd` (gate
`field`). The 5-run blast and collapse frame budget with a big fire
burning is in README.md under "Next update Piece 7: fire polish". All of these
run headless: the look has not been judged on a screen and no GPU test ran
here, so check the fire look on your machine.

### Slow motion

Hold **Q** to slow the whole world down and let go to go back to normal
speed. The Esc panel has a **Slow motion** slider from 0.9x down to 0.1x; the
default is 0.25x (a quarter speed). A line at the top of the screen shows
SLOW MOTION and the set speed while it is on, and a sound made while slowed
plays deeper. Everything slows together: physics, falling walls, debris,
fire, smoke, particles, shockwaves and weapon timers. The speed eases in and
out over a fraction of a second, not a hard snap. Pause, Esc, losing window
focus, RESET MAP and stopping the game all return the world to normal speed
at once.

### Screen shake

The Esc panel has a **SHAKE** slider from 0 to 100. The default is 25: at that
setting a nuke at point blank moves the camera about 7 cm and turns it about
0.3 degrees, a soft kick. A rocket is about 3 cm. Drag it to 0 to stop the
camera from moving at all; recoil still kicks the aim. At 100 the same nuke
moves up to about 29 cm, with the turn capped at 0.69 degrees. The setting is
saved with the graphics settings and comes back next time.

Blasts, hammer hits, heavy landings and the nuke all feed the shake. Distance
cuts it with a cubic falloff and nothing past 18 m shakes the view (60 m for
the nuke).

### Support and rubble

Floors and beams hold at their edges. If the middle goes, the floor hangs for
a moment, bends under the weight above it, and then breaks from the middle
outward. A thin bridge or a single-side arm lets go sooner.

A heavy slab that lands on a beam knocks the cells around it loose. Concrete
breaks into flat slabs, wood into long splinters along the grain, and glass
into many small shards. Small pieces that come to rest merge into a still
heap, so a big battle does not slow the game down.

## If something does not work

- **The window opens and closes at once.** Check that the file is a complete
  download of about 105 MB (at least 100 MB). Download it again if it is
  smaller.
- **The game starts but the screen is black.** Your graphics card needs
  Vulkan. Update your graphics driver.
- **The game is slow.** Press Esc and pick a lower preset in GRAPHICS. If the
  rubble gets heavy, press R to clear the map.
- **No sound.** Check the Windows volume mixer. The game starts the wind and
  fire loops at a low volume.

## Technical details

Godot 4.8-stable, Windows x86_64, Forward+ renderer (Vulkan).
The exported exe has the game data inside it, so it runs alone.

Two blast recordings are public domain and come from Wikimedia Commons:
`Explosion-LS100155.ogg` and `Explosion 10.ogg`. All other sounds are made in
code.
