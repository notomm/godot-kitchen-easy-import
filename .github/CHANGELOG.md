# Changelog

## [1.0.0-beta.1]

The first version.

- Whisk: a collection becomes a MeshLibrary, and each level a scene with a GridMap. A level brings its MeshLibrary with it.
- Diffuser: effects, the world (environment, sky, lights), meshes and the whole scene, each as its own scene. The same mesh is only imported once.
- Spatula: one character with its animations, every character of a kit, animation libraries, and the whole scene with its cutscenes. A model already in the project is not copied again.
- Ladle (Kitchen Suite 1.0.0-beta.7 or newer): each artboard of a .ladl project becomes a scene with its animations, working buttons, shaders, puppet warps, sprite sheets and 3D views. Pictures, fonts and 3D models that several artboards use come in once.
- Pan: the audio of a .pan project and its kits, or a kit folder exported from Pan, with an AudioStreamRandomizer for each folder.
- Rendered videos (converted to Ogg Theora with FFmpeg when needed, plus a VideoStreamPlayer scene) and pictures (numbered pictures become SpriteFrames).
- res://kitchen/.kitchen_registry.json remembers what came from where: re-import changed files, and find files that moved.
