# Dusk Relay for Godot

This is a Godot implementation of [Dusk Relay](https://github.com/MachineCheckException/Dusk-Relay/tree/9478e6eda0e4f1c7de47228eb3119e298868f556). The Spillway layout, combat design, original pixel art, lettering, HUD and sound design come from that project. The pixel art is stored here as editable PNG files. The engine code is GDScript and Godot shaders. See [LICENSE](LICENSE) and [GPL-2.0](licenses/GPL-2.0.txt).

The arena interface uses [Roboto Condensed](https://github.com/google/fonts/tree/main/ofl/robotocondensed), Copyright 2011 The Roboto Project Authors. See the [SIL Open Font License 1.1](licenses/RobotoCondensed.txt).

The optional 256-color display uses a lookup texture in `art/ui/palette.png` generated from the [Freedoom base palette](https://github.com/freedoom/freedoom/blob/feecabe22fd1da73a149ca8abd2b0b82026347bf/lumps/playpal/playpal-base.lmp). The associated copyright and license are reproduced in [Freedoom.txt](licenses/Freedoom.txt). No music or third-party game engine source is included.

The Dust II training, bot, duel and team modes use map geometry and 34 textures supplied by the user in `de_dust2-cs-map.zip`. The converted mesh, collision data, baked lighting, floor plan and textures are in `art/dust_ii/`. Dust II images in the documentation show this content. The map and its textures are third-party material. The Dusk Relay source license does not grant redistribution rights for them. The supplied map is included in this repository and in the local test builds.

The Tide and Ember models, Pulse, Scatter, Viper, Pike and DART equipment, first-person arms and the accompanying Blender construction scripts were made for Dusk Relay. The gunshot, footstep and landing samples in `art/effects/` are original generated sound effects edited for this game.

The original [Overload container terminal](docs/arenas/terminal.md), its simplified collision shapes, mini-map, handmade industrial materials and Blender source were created for this project. The terminal does not use any of the supplied Dust II geometry or textures.

The [Shift factory](docs/arenas/factory.md) includes an original Blender model, textures, overview and traversal layout made for this game.

The [Top Floor rooftops](docs/arenas/roofs.md), including the overhead map, railings, buildings and Blender sources, are original to this project.

The [After Hours mall](docs/arenas/mall.md) was designed and modelled for this project, including the overhead map, surfaces and both atrium levels.

The [Sector N laboratory](docs/arenas/lab.md), its Blender sources and tactical map are original assets made for this game.

[Godot Engine](https://godotengine.org/license/) is distributed separately. The local macOS development bundle includes a copy of the user's Godot executable. Its credits and third-party notices are generated from the local engine into `Contents/Resources/Licenses`.
