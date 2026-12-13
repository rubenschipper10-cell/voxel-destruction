# How to play Voxel Destruction

You need Windows 10 or 11, 64-bit. The game is 36 MB.

## Step 1 - Get the three files

Download these three files and keep them together:

| File | Size |
| --- | --- |
| `VoxelDestruction-part1.bin` | 20 MB |
| `VoxelDestruction-part2.bin` | 16 MB |
| `PLAY.bat` | 1 KB |

The chat can only send 25 MB at one time. That is why the game comes in two
parts. The two parts are one ZIP file, cut in half.

Alternative: download the whole ZIP (36 MB) in one file:
<https://filebin.net/voxel-destruction-v010/destruction-godot-base-win.zip>

The link is temporary and expires after about 6 days. Ask in the chat for a
new link if it does not work.

## Step 2 - Put all three files in one folder

Windows saves all downloads in the folder `Downloads`. If the three files are
there, you are ready. Do not move only one of them.

## Step 3 - Double-click PLAY.bat

The script does three things:

1. Joins the two parts into `VoxelDestruction.zip`.
2. Unpacks the ZIP into a new folder called `VoxelDestruction`.
3. Starts `VoxelDestruction.exe`.

The first start takes about 10 seconds. After that the game starts at once.

### If Windows shows "Windows protected your PC"

Click **More info**, then **Run anyway**. The program has no signature.
This warning is normal for a new game.

### Next time you want to play

Open the folder `VoxelDestruction` and double-click `VoxelDestruction.exe`.
You do not need `PLAY.bat` again.

## Controls

| Input | Action |
| --- | --- |
| Mouse | look |
| Left click | fire the explosive ball |
| W A S D | walk |
| Shift | run |
| Space | jump |
| Esc | pause and free the mouse |
| Click | play again |
| Alt+F4 | quit |

## If something does not work

- **The window opens and closes at once.** Make sure all three files are in
  the same folder, then run `PLAY.bat` again.
- **"VoxelDestruction.exe is not found".** The unpack failed. Check that the
  two part files are complete: 20,971,520 bytes and 16,537,251 bytes.
- **The game starts but the screen is black.** Your graphics card needs
  Vulkan. Update your graphics driver.
- **The game is slow.** Open the game settings and lower the shadow size or
  turn off MSAA.

## Technical details

Godot 4.8-stable, Windows x86_64, Forward+ renderer (Vulkan).
The exported exe has the game data inside it, so it runs alone.
