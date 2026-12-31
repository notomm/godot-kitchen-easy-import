<p align="center"><img src="icon.png" width="96" alt=""></p>

# Kitchen Easy Import

A Godot 4 editor plug-in that brings [Kitchen Suite](https://github.com/notomm/kitchen-suite) projects into your game. Pick a `.wsk`, `.dfsr`, `.spat`, `.ladl` or `.pan` file, choose what you want from it, and it lands in your project ready to use: MeshLibraries and GridMap levels, particle effects, characters with their animations, cutscenes, interfaces, audio kits, and rendered videos and pictures.

| From | You get |
|---|---|
| **Whisk** `.wsk` | A **MeshLibrary** (`.meshlib`) with every piece, Whisk's shaders and idle animations included. Each **level** becomes a scene with a **GridMap**, and it brings its MeshLibrary with it. |
| **Diffuser** `.dfsr` | Each **effect** (GPUParticles3D) as its own scene, the **world** (WorldEnvironment, sky, lights) as one scene, each **mesh** as a scene (the same mesh only once), and the **whole scene** with its AnimationPlayer. |
| **Spatula** `.spat` | **One character** with its animations, **every character** of a kit, **AnimationLibrary** resources, and the **whole scene** with its **cutscenes** (AnimationPlayer). A model that's already in your project isn't copied again. |
| **Ladle** `.ladl` | Each **artboard** as a scene of Control nodes with its **AnimationPlayer**, working buttons, shaders and 3D views. Artboards share their pictures, fonts and models. Needs Kitchen Suite 1.0.0-beta.7 or newer. |
| **Pan** `.pan` | The project's **audio** and each **audio kit** it carries, folder by folder, with an **AudioStreamRandomizer** for each folder (great for footsteps and hits). A kit folder made with Pan's *Export kit…* works too. |
| **Rendered videos and pictures** from Spatula and Diffuser | Videos as Ogg Theora (`.ogv`, the format Godot plays) with a ready **VideoStreamPlayer** scene. Numbered pictures (`smoke_0001.png`, `smoke_0002.png`, …) become one **SpriteFrames** animation. |

## What you need

- **Godot 4.2 or newer.**
- **Kitchen Suite 1.0.0-beta.3 or newer** on the same computer, for Whisk, Diffuser and Spatula files (1.0.0-beta.7 or newer for Ladle). The plug-in asks the program itself to export the file, so what you get is exactly what the program's own *File ▸ Export ▸ Godot* gives. The program runs hidden for a few seconds and closes by itself. You can keep it open while you import.
- Pan files don't need Pan: the plug-in reads them itself.
- **FFmpeg** (optional), to convert videos that aren't `.ogv` and sounds that Godot can't play (FLAC, Opus, M4A…). Without it, those files are copied as they are and the plug-in tells you which ones.

## Install

**From the Asset Library:** in Godot, open the **AssetLib** tab, search for *Kitchen Easy Import*, download it and install.

**From a release:** download `kitchen-easy-import.zip` from [Releases](https://github.com/notomm/godot-kitchen-easy-import/releases) and unzip it into your project, so you have `addons/kitchen_easy_import/`.

Then turn it on: **Project ▸ Project Settings ▸ Plugins ▸ Kitchen Easy Import ▸ Enable**.

## Use it

1. **Project ▸ Tools ▸ Kitchen Easy Import ▸ Import Kitchen files…**
2. Pick one or more files. Each project gets its own dialog, and videos and pictures share one.
3. Choose what to import and where it goes, then press **Import**.

By default, files go to `res://kitchen/<program>/<project name>/`. You can change the folder in each dialog, or change the default in **Project Settings ▸ Kitchen Easy Import ▸ Default Folder**.

**Importing again is safe.** The same file goes to the same place and writes over its own files, so the scenes that use them keep working. Files whose contents didn't change aren't touched. The dialog remembers the options you picked last time.

The **Kitchen Easy Import** menu also has:

- **Re-import changed files**: imports again every file you changed in a Kitchen program since you last imported it.
- **Find moved files…**: if you moved or renamed a project file, point to where it is now. Importing a moved file also finds its earlier import by itself.
- **Where are the Kitchen programs?**: shows which programs were found and where.

### The registry

`res://kitchen/.kitchen_registry.json` remembers which files you imported, where from, with which options, and what they became in your project. It's how re-importing, finding moved files and not copying the same model twice work. Commit it with your project. If you delete it, the next import simply starts fresh.

### When a program isn't found

Every Kitchen program registers itself when it starts, so start Whisk, Diffuser, Spatula or Ladle once after installing Kitchen Suite. If you keep the programs somewhere unusual, set their paths in **Editor Settings ▸ Kitchen Easy Import ▸ Programs**.

## How it works

Whisk, Diffuser, Spatula and Ladle have a hidden *export job* mode: `--kitchen-export=<spec.json>` opens a project with no window, runs the program's own Godot exporter into a temporary folder, and quits. The plug-in copies the result into your project, fixes the paths inside the scenes, builds the MeshLibrary, GridMaps, effect scenes and so on, and writes down what it did in the registry. The job format is documented in Kitchen Suite's [docs/EXPORT_JOBS.md](https://github.com/notomm/kitchen-suite/blob/main/docs/EXPORT_JOBS.md).

## Development

`project.godot` in this repository is a small test project with the plug-in turned on. `tests/run.sh` imports real Kitchen files with the plug-in and checks the results (see the comments in it). These files aren't part of the download.

Releases: put the new version in `addons/kitchen_easy_import/plugin.cfg` and in `.github/CHANGELOG.md`, commit, and push a tag with the same version (`v1.0.0`). GitHub Actions builds `kitchen-easy-import.zip` and publishes the release.

## License

MIT. See [LICENSE](LICENSE). Made by the Kitchen Suite contributors.

Kitchen Suite itself is GPL-3.0. This plug-in contains none of its code: it only starts the programs you have installed.
