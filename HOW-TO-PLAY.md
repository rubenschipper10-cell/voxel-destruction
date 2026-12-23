# How to play Voxel Destruction

Version 0.16.0. You need Windows 10 or 11, 64-bit. The game is one file, about 105 MB.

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
| Esc | pause and free the mouse |
| Esc, then RESET MAP | put the whole map back |
| Esc, then GRAPHICS | preset, window mode and resolution |
| Esc, then UPDATES | check for updates |
| Click | play again |
| Alt+F4 | quit |

### Reset the map

Press **R**, or press Esc and click **RESET MAP**. Every cell comes back, all
debris and fire go, every prop stands where it started, the goal goes to 0 and
you go back to the start point. It takes under a second and the screen does not
reload.

### Goal

The corner shows how much of the city you have destroyed and how many fuel
tanks are left. Blow up every fuel tank, or take the whole city apart. The
percent counts only the parts that can come down, so 100% is possible.

### Flying

Press **V** to fly. In fly mode, **Space** goes up, **Ctrl** goes down and
**Shift** is fast. The move keys follow where you look. Press **V** again to
land; gravity takes over. You pass through walls while flying, and the HUD
shows the fly controls.

### Graphics

Press Esc to pause. The GRAPHICS panel lets you pick a preset (LOW, MEDIUM,
HIGH, ULTRA), the window mode, the resolution and the SHAKE strength. The
choice is saved and comes back the next time you start the game. MEDIUM is
the default.

ULTRA and HIGH turn on bounce light and screen reflections. If the game is
slow, pick MEDIUM or LOW.

### Destruction

Walls and floors need support. When a hit removes the support, the part above
fails at once and falls as slabs that keep the shape they broke off with.

A hit leaves a cracked rim around the hole. The cracks look darker. A second
hit on the same spot breaks deeper, and badly cracked concrete or wood can
give way under its own weight. Cracks clear when you reset the map.

When rubble comes to rest, it becomes a solid heap. New pieces land on the
heap instead of falling through it.

Rubble breaks again when it lands hard. A piece that stops lies flat and stays
put, so heaps stack. Concrete falls fast and thuds. Wood tumbles and slides.
Glass breaks into many small shards. Wood burns and spreads fire. Gas barrels
fly away and blow up.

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
