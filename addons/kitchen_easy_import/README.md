# Kitchen Easy Import

Brings Kitchen Suite projects into Godot 4: Whisk MeshLibraries and GridMap levels, Diffuser effects and worlds,
Spatula characters, animations and cutscenes, Ladle interfaces, Pan audio kits, and rendered videos and pictures.

Turn it on in Project ▸ Project Settings ▸ Plugins, then use Project ▸ Tools ▸ Kitchen Easy Import ▸ Import Kitchen files…

- Whisk, Diffuser and Spatula files need Kitchen Suite 1.0.0-beta.3 or newer on the same computer: the program exports
  the file itself (hidden, for a few seconds), so you get exactly what its own Godot export gives.
- Ladle files need Kitchen Suite 1.0.0-beta.7 or newer.
- Pan files don't need Pan.
- FFmpeg (optional) converts videos to .ogv and sounds Godot can't play.

Files go to res://kitchen/<program>/<project>/ unless you choose another folder. res://kitchen/.kitchen_registry.json
remembers what came from where, so importing again writes over the same files, and moved files can be found again.

Full guide: https://github.com/notomm/godot-kitchen-easy-import
MIT license. Made by the Kitchen Suite contributors.
