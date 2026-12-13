# Source

Voxel Destruction v0.6.0, made with Godot 4.8-stable.

The full project is in the v0.6.0 release, in the source archive asset.
Unpack it and open `project.godot` in Godot 4.8.

Headless checks:

```
godot --headless --path . --import
godot --headless --path . --script res://tools/smoke_test.gd
```

Publish a new version: `python tools/publish.py 0.7.0` (asks for a GitHub token when `GH_TOKEN` is not set).
