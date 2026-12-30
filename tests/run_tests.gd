extends RefCounted
## End-to-end test, run by tests/run.sh:
##   KEI_TEST=res://tests/run_tests.gd godot --headless --editor --path .
## It imports real files made by the Kitchen programs (paths from tests/samples.json) and checks what lands in the project.

const Context := preload("res://addons/kitchen_easy_import/core/kei_context.gd")
const Import := preload("res://addons/kitchen_easy_import/core/kei_import.gd")
const Files := preload("res://addons/kitchen_easy_import/core/kei_files.gd")

var fails := 0


func check(cond: bool, what: String) -> void:
	print(("  ok    " if cond else "  FAIL  ") + what)
	if not cond:
		fails += 1


func exists(p: String) -> bool:
	return FileAccess.file_exists(Files.globalize(p))


func run(_plugin) -> int:
	var s: Dictionary = Files.read_json("res://tests/samples.json", {})
	var es := EditorInterface.get_editor_settings()
	for id in s.get("programs", {}):
		es.set_setting("kitchen_easy_import/programs/" + id, s.programs[id].exe)
		es.set_setting("kitchen_easy_import/programs/" + id + "_args", s.programs[id].args)

	print("\n== path rewriting")
	var t := Files.rewrite_paths('[ext_resource type="Texture2D" uid="uid://abc" path="res://diffuser/a.png" id="1"]', "tscn", "res://kitchen/diffuser/X", "res://kitchen/diffuser/X", {})
	check(t == '[ext_resource type="Texture2D" path="res://kitchen/diffuser/X/diffuser/a.png" id="1"]', "Diffuser res:// paths move under the import folder")
	t = Files.rewrite_paths('[ext_resource type="PackedScene" path="../models/a.glb" id="1"]', "tscn", "res://kitchen/spatula/H/characters/characters", "", {"res://kitchen/spatula/H/characters/models/a.glb": "res://kitchen/spatula/H/scene/models/a.glb"})
	check(t.contains('path="res://kitchen/spatula/H/scene/models/a.glb"'), "relative paths become res:// paths, and deduped files point to the copy already there")

	print("\n== Whisk")
	var inf := Import.describe([s.whisk])
	check(inf.get("program") == "whisk" and inf.levels.size() >= 1, "reads the collection: " + str(inf.get("summary")))
	var r := await _import([s.whisk], inf)
	check(r.ok, "import finished " + str(r.get("error", "")))
	var lib_path: String = inf.dest.path_join(Files.safe_name(inf.name) + ".meshlib")
	var lib = load(lib_path) if exists(lib_path) else null
	check(lib is MeshLibrary and lib.get_item_list().size() == inf.pieces, "MeshLibrary with %d item(s)" % inf.pieces)
	if lib is MeshLibrary:
		check(lib.get_item_shapes(lib.get_item_list()[0]).size() > 0, "items have collision")
	var lvl: String = inf.dest.path_join("levels").path_join(Files.safe_name(inf.levels[0].name) + ".tscn")
	var ps = load(lvl) if exists(lvl) else null
	check(ps is PackedScene, "level scene " + lvl)
	if ps is PackedScene:
		var n: Node = ps.instantiate()
		var gm: GridMap = n.get_node_or_null("GridMap")
		check(gm != null and gm.mesh_library != null and gm.get_used_cells().size() == inf.levels[0].cells, "GridMap uses the MeshLibrary and has %d cell(s)" % inf.levels[0].cells)
		n.free()
	var created: int = r.created.size()
	r = await _import([s.whisk], inf)
	check(r.ok and r.created.size() <= created, "a second import writes over the same files (%d new now)" % r.created.size())

	print("\n== Diffuser")
	inf = Import.describe([s.diffuser])
	check(inf.get("program") == "diffuser", "reads the project: " + str(inf.get("summary")))
	var opt := Import.defaults(inf.options)
	opt.meshes = true
	r = await _import([s.diffuser], inf, opt)
	check(r.ok, "import finished " + str(r.get("error", "")))
	var eff: String = inf.dest.path_join("effects/Fire.tscn")
	check(exists(eff) and load(eff).instantiate() is GPUParticles3D, "effect scene with a GPUParticles3D")
	var world: String = inf.dest.path_join(Files.safe_name(inf.name) + "_world.tscn")
	if exists(world):
		var w: Node = load(world).instantiate()
		check(w.find_children("*", "DirectionalLight3D").size() + w.find_children("*", "OmniLight3D").size() >= 2, "world scene with the lights")
		w.free()
	else:
		check(false, "world scene " + world)
	check(exists(inf.dest.path_join("meshes/Box.tscn")), "mesh scene")
	var full: String = inf.dest.path_join(Files.safe_name(inf.name) + ".tscn")
	check(exists(full) and load(full) is PackedScene and not Files.read_text(full).contains("\"res://diffuser/"), "whole scene, paths fixed")
	var inf2 := inf.duplicate()
	inf2.dest = inf.dest + "_copy"
	r = await _import([s.diffuser], inf2, opt)
	check(r.ok and not exists(inf2.dest.path_join("meshes/Box.tscn")), "the same mesh imported again is not copied twice")

	print("\n== Spatula")
	inf = Import.describe([s.spatula])
	check(inf.get("program") == "spatula" and inf.models.size() > 0, "reads the project: " + str(inf.get("summary")))
	opt = Import.defaults(inf.options)
	opt.mode = "character"
	opt.library = true
	opt.scene = true
	r = await _import([s.spatula], inf, opt)
	check(r.ok, "import finished " + str(r.get("error", "")))
	var ch: String = inf.dest.path_join(inf.models[0]).path_join("characters").path_join(inf.models[0] + ".tscn")
	check(exists(ch) and load(ch) is PackedScene, "character scene " + ch)
	var sc: String = inf.dest.path_join("scene").path_join(Files.safe_name(inf.name) + ".tscn")
	check(exists(sc) and load(sc) is PackedScene, "whole scene " + sc)
	var glbs := 0
	for f in Files.list_files(Files.globalize(inf.dest)):
		if f.ends_with(".glb"):
			glbs += 1
	check(glbs == 1, "the model is in the project once (%d .glb)" % glbs)

	print("\n== Pan")
	inf = Import.describe([s.pan])
	check(inf.get("program") == "pan", "reads the project: " + str(inf.get("summary")))
	r = await _import([s.pan], inf)
	check(r.ok and exists(inf.dest.path_join("audio/Roar.wav")), "project audio")
	check(exists(inf.dest.path_join("kits/Creature/Growls/growl_1.wav")), "kit sound in its folder")
	check(exists(inf.dest.path_join("kits/Creature/Growls/Growls_random.tres")), "AudioStreamRandomizer for the folder")
	check(r.warnings.any(func(w): return w.contains("synthesizer")), "warns about synth sounds")
	inf = Import.describe([s.pan_folder])
	r = await _import([s.pan_folder], inf)
	check(r.ok and exists(inf.dest.path_join("Footsteps/Footsteps_random.tres")), "kit folder with a randomizer")
	check(exists(inf.dest.path_join("Hits/hit.ogg")), "FLAC converted to Ogg with FFmpeg")

	print("\n== Rendered media")
	inf = Import.describe(s.media)
	check(inf.get("program") == "media" and inf.videos == 1 and inf.sequences == 1, "groups the files: " + str(inf.get("summary")))
	opt = Import.defaults(inf.options)
	opt.program = "diffuser"
	r = await _import(s.media, inf, opt)
	var mdest: String = inf.dest.replace("/media/", "/diffuser/")
	check(r.ok and exists(mdest.path_join("videos/turntable.ogv")), "MP4 converted to Ogg Theora")
	check(exists(mdest.path_join("videos/turntable.tscn")), "VideoStreamPlayer scene")
	var sf_path: String = mdest.path_join("pictures/smoke/smoke_frames.tres")
	var sf = load(sf_path) if exists(sf_path) else null
	check(sf is SpriteFrames and sf.get_frame_count("default") == 4, "SpriteFrames with 4 frames")
	check(exists(mdest.path_join("pictures/poster.png")), "single picture")

	if s.has("ladle"):
		print("\n== Ladle")
		inf = Import.describe([s.ladle])
		check(inf.get("program") == "ladle", "reads the project: " + str(inf.get("summary")))
		r = await _import([s.ladle], inf)
		check(r.ok and r.items.size() == inf.pieces.size(), "every artboard is a scene: %s %s" % [r.get("error", ""), r.get("warnings", [])])
		for id in r.get("items", []):
			var it: Dictionary = Files.read_json("res://kitchen/.kitchen_registry.json", {}).items[id]
			var ui: Node = load(it.main).instantiate() if exists(it.main) else null
			check(ui is Control and it.files.all(func(f): return exists(f)), "%s opens, with its %d file(s)" % [it.main, it.files.size()])
			if ui == null:
				continue
			var player: AnimationPlayer = ui.get_node_or_null("AnimationPlayer")
			for a in it.get("animations", []):
				check(player != null and player.get_animation_list().size() > 0, "animation " + str(a))
			for v in ui.find_children("*", "SubViewport", true, false):
				if v.own_world_3d:
					check(v.find_children("*", "Camera3D", true, false).size() == 1 and v.find_children("*", "MeshInstance3D", true, false).size() > 0, "3D view with its camera and models")
			ui.free()
		var made: int = r.created.size()
		r = await _import([s.ladle], inf)
		check(r.ok and r.created.size() == 0, "a second import changes nothing (%d of %d)" % [r.created.size(), made])

	print("\n== Dialogs")
	for paths in [[s.whisk], [s.diffuser], [s.spatula], [s.pan], [s.pan_folder], s.media] + ([[s.ladle]] if s.has("ladle") else []):
		var di := Import.describe(paths)
		var dlg = preload("res://addons/kitchen_easy_import/ui/kei_dialog.gd").new()
		dlg.setup(di, Import.defaults(di.options), paths)
		EditorInterface.get_base_control().add_child(dlg)
		var o: Dictionary = dlg.options()
		check(o.size() == di.options.size() and dlg.destination().begins_with("res://kitchen/"), "%s dialog: %s" % [di.program, o])
		dlg.free()

	print("\n== Registry")
	var reg: Dictionary = Files.read_json("res://kitchen/.kitchen_registry.json", {})
	check(reg.get("sources", {}).has(s.whisk) and reg.items.size() > 5, "remembers %d item(s) from %d file(s)" % [reg.get("items", {}).size(), reg.get("sources", {}).size()])

	print("\n%s: %d failure(s)" % ["PASSED" if fails == 0 else "FAILED", fails])
	Files.write_text("res://tests/result.txt", "PASSED" if fails == 0 else "FAILED %d" % fails)
	return 0 if fails == 0 else 1


func _import(paths: Array, inf: Dictionary, opt := {}) -> Dictionary:
	var ctx := Context.new()
	var o := Import.defaults(inf.options)
	o.merge(opt, true)
	return await Import.run(ctx, paths, o, inf.dest)
