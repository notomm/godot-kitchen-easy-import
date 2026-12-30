@tool
extends RefCounted
## Runs one import: picks the importer for the file, works out where it goes, remembers it in the registry.

const Files := preload("kei_files.gd")
const Context := preload("kei_context.gd")
const IMPORTERS := {
	"whisk": preload("../importers/kei_whisk.gd"),
	"diffuser": preload("../importers/kei_diffuser.gd"),
	"spatula": preload("../importers/kei_spatula.gd"),
	"ladle": preload("../importers/kei_ladle.gd"),
	"pan": preload("../importers/kei_pan.gd"),
	"media": preload("../importers/kei_media.gd"),
}


static func program_for(path: String) -> String:
	if DirAccess.dir_exists_absolute(path):
		return "pan"
	var ext := path.get_extension().to_lower()
	for k in IMPORTERS:
		if ext in IMPORTERS[k].EXTENSIONS:
			return k
	return ""


## { program, name, summary, options: [...], error? } for the dialog.
static func describe(paths: Array) -> Dictionary:
	var program := program_for(paths[0])
	if program == "":
		return {"error": "Kitchen Easy Import doesn't know %s files." % paths[0].get_extension()}
	var imp = IMPORTERS[program]
	var inf: Dictionary = imp.info_many(paths) if program == "media" else imp.info(paths[0])
	if inf.has("error"):
		return inf
	inf["program"] = program
	inf["options"] = imp.options(inf)
	var reg := preload("kei_registry.gd").new()
	var before: Dictionary = reg.source(paths[0])
	inf["dest"] = before.get("dest", Context.default_dest(inf.get("program") if program != "media" else "media", inf.get("name", program)))
	inf["previous"] = before.get("options", {})
	return inf


static func defaults(options: Array, previous := {}) -> Dictionary:
	var o := {}
	for d in options:
		o[d.key] = previous.get(d.key, d.get("default"))
	return o


## Imports `paths` (one project, or several media files) with these options into `dest`.
## Returns { ok, items, created, reused, warnings, main, error? }.
static func run(ctx: Context, paths: Array, opt: Dictionary, dest: String) -> Dictionary:
	var program := program_for(paths[0])
	var imp = IMPORTERS[program].new()
	var src: String = paths[0]
	if program == "media" and opt.get("program", "") != "":
		dest = dest.replace("/media/", "/%s/" % opt.program)
	var res: Dictionary
	if program == "media":
		res = await imp.run_many(ctx, paths, opt, dest)
	else:
		res = await imp.run(ctx, src, opt, dest)
	if res.has("error"):
		return {"ok": false, "error": res.error, "warnings": ctx.warnings}
	if program != "media":
		var moved: String = ctx.registry.moved_source(src, program, res.get("items", []))
		if moved != "":
			ctx.registry.relink(moved, src)
			ctx.say("Found again: %s was imported before from %s." % [src.get_file(), moved])
		ctx.registry.set_source(src, {"program": program, "mtime": Files.mtime(src), "options": opt, "dest": dest,
			"items": res.get("items", []), "imported": Time.get_datetime_string_from_system(false, true)})
	else:
		for p in paths:
			ctx.registry.set_source(p, {"program": "media", "mtime": Files.mtime(p), "options": opt, "dest": dest,
				"items": res.get("items", []).filter(func(i): return i.ends_with(p) or i.contains(p.get_basename())), "imported": Time.get_datetime_string_from_system(false, true)})
	ctx.registry.save()
	if Engine.is_editor_hint():
		EditorInterface.get_resource_filesystem().scan()
	return {"ok": true, "items": res.get("items", []), "main": res.get("main", dest), "created": ctx.created, "reused": ctx.reused, "warnings": ctx.warnings}
