@tool
extends RefCounted
## Ladle (.ladl): Ladle exports its artboards for Godot (an export job), and each one becomes a scene: Control nodes and an
## AnimationPlayer, with the pictures, fonts, shaders, 3D models and scripts it uses. Artboards of one project share those.

const Files := preload("../core/kei_files.gd")
const PROGRAM := "ladle"
const EXTENSIONS := ["ladl"]
const IMPORTED := ["glb", "png", "svg", "jpg", "webp", "ttf", "otf", "woff2"]


static func info(path: String) -> Dictionary:
	var b := Files.read_zip_file(path, "project.json")
	var doc = JSON.parse_string(b.get_string_from_utf8()) if b.size() else null
	if typeof(doc) != TYPE_DICTIONARY or doc.get("format") != "ladle-project":
		return {"error": "This is not a Ladle project."}
	var pieces := []
	for p in doc.get("pieces", []):
		if not p.get("comp", false):  # a component is part of the artboards that use it
			pieces.append(str(p.get("name", "Artboard")))
	if pieces.is_empty():
		return {"error": "This Ladle project has no artboards."}
	return {"name": str(doc.get("name", path.get_file().get_basename())), "pieces": pieces, "summary": "%d artboard(s): %s" % [pieces.size(), ", ".join(pieces)]}


static func options(inf: Dictionary) -> Array:
	var pieces: Array = inf.get("pieces", [])
	return [
		{"key": "mode", "type": "choice", "label": "Artboards", "default": "all", "choices": [
			{"value": "all", "label": "Every artboard, each as its own scene"},
			{"value": "one", "label": "One artboard"}]},
		{"key": "piece", "type": "choice", "label": "Which artboard", "default": pieces[0] if pieces.size() else "",
			"choices": pieces.map(func(p): return {"value": p, "label": p}), "show_if": {"mode": "one"}},
	]


func run(ctx, path: String, opt: Dictionary, dest: String) -> Dictionary:
	var r: Dictionary = await ctx.run_job(PROGRAM, path, ["pieces"], {"piece": opt.get("piece", "")} if opt.get("mode", "all") == "one" else {})
	if not r.get("ok", false):
		return {"error": r.get("error", "Ladle could not export the project.")}
	var items := []
	var main := ""
	var copied: Dictionary = ctx.install_tree(r.out.path_join("pieces"), dest)
	await ctx.scan_and_wait()
	# Pictures, fonts and models first: the scenes that use them open right after.
	await ctx.import_now(copied.files.filter(func(f): return f.get_extension().to_lower() in IMPORTED))
	for it in r.items:
		var files := []
		for f in it.files:
			var planned: String = dest.path_join(str(f).trim_prefix("pieces/"))
			files.append(copied.map.get(planned, planned))
		var scene: String = dest.path_join(str(it.main).trim_prefix("pieces/"))
		if not load(scene) is PackedScene:
			ctx.warn("Godot could not open %s." % scene)
		ctx.registry.set_item(it.id, {"kind": it.kind, "main": scene, "files": files, "source": path, "animations": it.meta.get("animations", [])})
		items.append(it.id)
		if main == "":
			main = scene
		ctx.say("%s: %s" % [it.name, scene])
	ctx.remove_job(r)
	return {"items": items, "main": main}
