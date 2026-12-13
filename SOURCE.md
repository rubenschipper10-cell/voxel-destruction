# Source

Voxel Destruction v0.6.0, made with Godot 4.8-stable.

The project source is in this repo: [`source/voxel-destruction-0.6.0.tar.xz`](source/voxel-destruction-0.6.0.tar.xz).
The same archive is attached to the v0.6.0 release.

Unpack it and open `project.godot` in Godot 4.8:

```
tar -xJf source/voxel-destruction-0.6.0.tar.xz
```

Headless checks:

```
godot --headless --path . --import
godot --headless --path . --script res://tools/smoke_test.gd
```

Publish a new version: `python tools/publish.py 0.7.0` (asks for a GitHub token when `GH_TOKEN` is not set).
