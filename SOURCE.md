# Source

Voxel Destruction v0.7.0, made with Godot 4.8-stable.

The project source is in this repo as loose files: `project.godot`, `scenes/`,
`scripts/`, `shaders/`, `audio/`, `tools/` and the docs.
Open `project.godot` in Godot 4.8 to read or run it.

The same source is attached to the v0.7.0 release as
`voxel-destruction-0.7.0.tar.xz`, and the older archive is in `source/`.

Headless checks:

```
godot --headless --path . --import
godot --headless --path . --script res://tools/smoke_test.gd
```

Publish a new version: `python tools/publish.py 0.8.0` (it asks for a GitHub
token when `GH_TOKEN` is not set).
