@tool
extends RefCounted
## Spatula (.spat): Spatula exports for Godot (an export job) and the files come into the project:
##  one character with its animations, every character of a kit, animation libraries only, and the whole scene with its
##  cutscenes (AnimationPlayer). A model, texture or animation that is in the project already is not copied again.

const Files := preload("../core/kei_files.gd")
const PROGRAM := "spatula"
const EXTENSIONS := ["spat"]


static func info(path: String) -> Dictionary:
	var b := Files.read_zip_file(path, "project.json")
	var doc = JSON.parse_string(b.get_string_from_utf8()) if b.size() else null
	if typeof(doc) != TYPE_DICTIONARY or doc.get("format") != "spatula-project":
		return {"error": "This is not a Spatula project."}
	var models := []
	for o in doc.get("objects", []):
		if o.get("type") == "model":
			models.append(str(o.get("name", "model")))
	var anims := []
	var cuts := []
	for a in doc.get("anims", []):
		var n := str(a.get("name", ""))
		if n == "RESET":
			continue
		if a.get("cutscene", false):
			cuts.append(n)
		else:
			anims.append(n)
	return {"name": str(doc.get("name", path.get_file().get_basename())), "models": models, "anims": anims, "cutscenes": cuts,
		"summary": "%d model(s), %d animation(s), %d cutscene(s)" % [models.size(), anims.size(), cuts.size()]}


static func options(inf: Dictionary) -> Array:
	var models: Array = inf.get("models", [])
	var chars := models.map(func(m): return {"value": m, "label": m})
	return [
		{"key": "mode", "type": "choice", "label": "Characters", "default": "kit" if models.size() > 1 else ("character" if models.size() == 1 else "none"), "choices": [
			{"value": "character", "label": "One character with its animations"},
			{"value": "kit", "label": "Every character (kit), each with its animations"},
			{"value": "none", "label": "No characters"}]},
		{"key": "character", "type": "choice", "label": "Which character", "default": models[0] if models.size() else "", "choices": chars, "show_if": {"mode": "character"}},
		{"key": "library", "type": "check", "label": "Animation libraries (AnimationLibrary .tres)", "default": false},
		{"key": "scene", "type": "check", "label": "The whole scene with its cutscenes (AnimationPlayer)", "default": not (inf.get("cutscenes", []) as Array).is_empty() or models.is_empty()},
		{"key": "withAnims", "type": "check", "label": "Characters keep their animations", "default": true},
	]


func run(ctx, path: String, opt: Dictionary, dest: String) -> Dictionary:
	var what := []
	match opt.get("mode", "kit"):
		"character": what.append("character")
		"kit": what.append("kit")
	if opt.get("library", false):
		what.append("library")
	if opt.get("scene", false):
		what.append("scene")
	if what.is_empty():
		return {"items": []}
	var r: Dictionary = await ctx.run_job(PROGRAM, path, what, {"character": opt.get("character", ""), "withAnims": opt.get("withAnims", true)})
	if not r.get("ok", false):
		return {"error": r.get("error", "Spatula could not export the project.")}
	var items := []
	var main := ""
	var all_files := []
	for it in r.items:
		var folder: String = it.folder
		var target := dest.path_join(_folder_name(folder))
		var copied: Dictionary = ctx.install_tree(r.out.path_join(folder), target, "", ["README.txt"])
		all_files.append_array(copied.files)
		var m := target.path_join(str(it.main).trim_prefix(folder + "/"))
		m = copied.map.get(m, m)
		ctx.registry.set_item(it.id, {"kind": it.kind, "main": m, "files": copied.files, "source": path,
			"characters": it.meta.get("characters", []), "cutscenes": it.meta.get("cutscenes", [])})
		items.append(it.id)
		if main == "" or it.kind == "spatula-scene":
			main = m
		ctx.say("%s: %s (%d file(s))" % [str(it.kind).trim_prefix("spatula-").capitalize(), target, copied.files.size()])
		for c in it.meta.get("cutscenes", []) if it.kind == "spatula-scene" else []:
			var cid := "spatula:cutscene:%s:%s" % [it.name, c]
			ctx.registry.set_item(cid, {"kind": "cutscene", "main": m, "files": [m], "source": path})
			items.append(cid)
	await ctx.scan_and_wait()
	ctx.remove_job(r)
	return {"items": items, "main": main}


static func _folder_name(f: String) -> String:
	match f:
		"scene": return "scene"
		"kit": return "characters"
		"library": return "animations"
	return f.trim_prefix("character_")
