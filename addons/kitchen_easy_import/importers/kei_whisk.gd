@tool
extends RefCounted
## Whisk (.wsk): the collection becomes a MeshLibrary (.meshlib), and each level a scene with a GridMap that uses it.
## The meshes come from Whisk itself (an export job), so they look exactly as in Whisk's own Godot export.

const Files := preload("../core/kei_files.gd")
const PROGRAM := "whisk"
const EXTENSIONS := ["wsk"]


static func info(path: String) -> Dictionary:
	var c := Files.read_wsk(path)
	if c.is_empty():
		return {"error": "This is not a Whisk collection."}
	var levels := []
	for L in c.get("levels", []):
		levels.append({"id": str(L.get("id", "")), "name": str(L.get("name", "Level")), "cells": (L.get("cells", {}) as Dictionary).size()})
	var pieces := 0
	for p in c.get("pieces", []):
		if (p.get("parts", []) as Array).size():
			pieces += 1
	return {"name": str(c.get("name", path.get_file().get_basename())), "pieces": pieces, "levels": levels,
		"summary": "%d piece(s), %d level(s)" % [pieces, levels.size()]}


static func options(inf: Dictionary) -> Array:
	var lv := []
	for L in inf.get("levels", []):
		if L.cells > 0:
			lv.append({"value": L.id, "label": "%s (%d cells)" % [L.name, L.cells]})
	return [
		{"key": "library", "type": "check", "label": "MeshLibrary (.meshlib) with every piece", "default": true},
		{"key": "levels", "type": "list", "label": "Levels (scenes with a GridMap; they bring the MeshLibrary with them)", "choices": lv, "default": lv.map(func(x): return x.value)},
		{"key": "collision", "type": "check", "label": "Collision for each piece (trimesh)", "default": true},
		{"key": "previews", "type": "check", "label": "Previews in the GridMap palette", "default": true},
	]


func run(ctx, path: String, opt: Dictionary, dest: String) -> Dictionary:
	var levels: Array = opt.get("levels", [])
	if not opt.get("library", true) and levels.is_empty():
		return {"items": []}
	var what := ["library"]
	if not levels.is_empty():
		what.append("levels")
	var r: Dictionary = await ctx.run_job(PROGRAM, path, what, {"collision": opt.get("collision", true)})
	if not r.get("ok", false):
		return {"error": r.get("error", "Whisk could not export the collection.")}
	var out: String = r.out
	var items := []
	var lib_path := ""
	var lib_item := {}
	for it in r.items:
		if it.kind == "meshlib":
			lib_item = it
	if not lib_item.is_empty():
		var n := Files.safe_name(str(lib_item.name), "library")
		var copied: Dictionary = ctx.install_tree(out.path_join("library"), dest.path_join("library"), "", ["make_meshlibrary.gd"])
		await ctx.scan_and_wait()
		var glb: String = copied.map.get(dest.path_join("library").path_join(lib_item.meta.glb_name), dest.path_join("library").path_join(lib_item.meta.glb_name))
		await ctx.import_now([glb])
		lib_path = dest.path_join(n + ".meshlib")
		var lib = build_meshlib(ctx, glb, lib_item.meta, opt.get("previews", true))
		if lib == null:
			ctx.remove_job(r)
			return {"error": "Godot could not read the meshes Whisk exported (%s)." % glb}
		ctx.save_resource(lib, lib_path)
		ctx.registry.set_item(lib_item.id, {"kind": "meshlib", "main": lib_path, "files": copied.files + [lib_path], "source": path})
		items.append(lib_item.id)
		ctx.say("MeshLibrary: %s (%d items)" % [lib_path, lib.get_item_list().size()])
	for it in r.items:
		if it.kind != "level" or not (_level_id(it) in levels):
			continue
		var m: Dictionary = it.meta
		var lvl_path := dest.path_join("levels").path_join(Files.safe_name(str(it.name), "level") + ".tscn")
		var root := Node3D.new()
		root.name = Files.safe_name(str(it.name), "Level")
		var gm := GridMap.new()
		gm.name = "GridMap"
		gm.mesh_library = load(lib_path) if lib_path != "" else null
		gm.cell_size = Vector3(m.cell_size[0], m.cell_size[1], m.cell_size[2])
		gm.cell_center_y = m.get("cell_center_y", false)
		gm.set("data", {"cells": PackedInt32Array(m.cells)})
		root.add_child(gm)
		gm.owner = root
		ctx.save_scene(root, lvl_path)
		root.free()
		ctx.registry.set_item(it.id, {"kind": "level", "main": lvl_path, "files": [lvl_path], "deps": [lib_item.get("id", "")], "source": path})
		items.append(it.id)
		ctx.say("Level: " + lvl_path)
	ctx.remove_job(r)
	return {"items": items, "main": lib_path}


static func _level_id(it: Dictionary) -> String:
	var s := str(it.id).split(":")
	return s[s.size() - 1]


## The same MeshLibrary as Whisk's make_meshlibrary.gd: one item per piece, Whisk's shaders put back as ShaderMaterials.
static func build_meshlib(ctx, glb_path: String, meta: Dictionary, previews: bool) -> MeshLibrary:
	var packed = load(glb_path)
	if not packed is PackedScene:
		return null
	var root: Node = packed.instantiate()
	var surfaces: Dictionary = meta.get("surfaces", {})
	var base := glb_path.get_base_dir()
	var lib := MeshLibrary.new()
	var meshes: Array[Mesh] = []
	var id := 0
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		var mesh: Mesh = mi.mesh
		if mesh is ArrayMesh and not surfaces.is_empty():
			var am := (mesh as ArrayMesh).duplicate() as ArrayMesh
			for s in am.get_surface_count():
				var mat := am.surface_get_material(s)
				if mat != null and surfaces.has(mat.resource_name):
					am.surface_set_material(s, _material(ctx, mat, surfaces[mat.resource_name], base))
			mesh = am
		lib.create_item(id)
		lib.set_item_name(id, mi.name)
		lib.set_item_mesh(id, mesh)
		lib.set_item_mesh_transform(id, Transform3D.IDENTITY)
		if meta.get("collision", true):
			lib.set_item_shapes(id, [mesh.create_trimesh_shape(), Transform3D.IDENTITY])
		meshes.append(mesh)
		id += 1
	if previews and Engine.is_editor_hint() and DisplayServer.get_name() != "headless" and not meshes.is_empty():
		var pv := EditorInterface.make_mesh_previews(meshes, 96)
		for i in pv.size():
			lib.set_item_preview(i, pv[i])
	root.free()
	return lib


static func _material(ctx, src: Material, inf: Dictionary, base: String) -> Material:
	var shader = load(base.path_join(inf.get("shader", "")))
	if not shader is Shader:
		ctx.warn("Whisk shader missing: " + str(inf.get("shader")))
		return src
	var sm := ShaderMaterial.new()
	sm.shader = shader
	var tex: Dictionary = inf.get("textures", {})
	for u in tex:
		var t = load(base.path_join(tex[u]))
		if t != null:
			sm.set_shader_parameter(u, t)
	var bm := src as BaseMaterial3D
	if inf.get("atlas", false) and bm != null:
		sm.set_shader_parameter("albedo_tex", bm.albedo_texture)
		if bm.emission_enabled:
			sm.set_shader_parameter("emission_tex", bm.emission_texture)
	return sm
