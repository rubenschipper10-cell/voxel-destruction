# Source

Voxel Destruction v0.17.0, made with Godot 4.8-stable.

The project source is in this repo as loose files: `project.godot`, `scenes/`,
`scripts/`, `shaders/`, `audio/`, `tools/` and the docs.
Open `project.godot` in Godot 4.8 to read or run it.

Headless checks:

```
godot --headless --path . --import
godot --headless --path . --script res://tools/smoke_test.gd
godot --headless --path . --script res://tools/rubble_test.gd
```

Publish a new version: `python tools/publish.py 0.17.0` (it asks for a GitHub
token when `GH_TOKEN` is not set).
