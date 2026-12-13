# How to play Voxel Destruction

Version 0.9.0. You need Windows 10 or 11, 64-bit. The game is one file, 105 MB.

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
| Space | jump |
| 1 | Hammer |
| 2 | Rocket launcher |
| 3 | C4 |
| 4 | Nuke |
| 5 | Sonic gun |
| 6 | Cluster bomb |
| 7 | Grenade |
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
you go back to the start point. It takes about 0.2 s and the screen does not
reload.

### Goal

The corner shows how much of the block you have destroyed and how many fuel
tanks are left. Blow up every fuel tank, or take the whole block apart. The
percent counts only the parts that can come down, so 100% is possible.

### Graphics

Press Esc to pause. The GRAPHICS panel lets you pick a preset (LOW, MEDIUM,
HIGH, ULTRA), the window mode, the resolution and the SHAKE strength. The
choice is saved and comes back the next time you start the game. MEDIUM is
the default.

ULTRA and HIGH turn on bounce light and screen reflections. If the game is
slow, pick MEDIUM or LOW.

### Destruction

Walls and floors need support. When a hit removes the support, the part above
sags for a moment, drops grit and leans towards the hole. Then it falls as
slabs that keep the shape they broke off with.

Rubble breaks again when it lands hard. A piece that stops lies flat and stays
put, so heaps stack. Concrete falls fast and thuds. Wood tumbles and slides.
Glass breaks into many small shards. Wood burns and spreads fire. Gas barrels
fly away and blow up.

### The seven weapons

1. **Hammer** - a short, heavy swing. It knocks a small bite out of the
   nearest wall. No cooldown. It does not shake the view.
2. **Rocket launcher** - an explosive ball. Six rockets in the drum. Press F
   to reload. Firing it does not shake the view.
3. **C4** - stick up to eight charges on walls, floors or ceilings. Each
   charge blinks red and has a wire. Press G to blow them all at once.
4. **Nuke** - three shells. It takes a big bite out of the block in about
   1.5 s, then sends up a mushroom cloud. Reload is 8 s. Stand back.
5. **Sonic gun** - a wide, flat wave. It shatters glass and breaks a face
   without a deep crater. Cooldown is 4 s.
6. **Cluster bomb** - a shell that bursts in the air and drops ten small
   bombs over a wide area. Three shells, 5 s reload.
7. **Grenade** - throw it, it bounces off walls, and it blows after 3 s or on
   a hard hit. Six grenades.

The bottom right of the screen shows every weapon with its key and ammo. The
active weapon, its full ammo and its cooldown bar sit above that list.

### Screen shake

The Esc panel has a **SHAKE** slider from 0 to 100. The default is 25, which
is already a big cut from older versions. Drag it to 0 to stop the camera
from moving at all. The setting is saved with the graphics settings.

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
  download of 104,739,344 bytes. Download it again if it is smaller.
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
