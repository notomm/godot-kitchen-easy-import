@tool
extends RefCounted
## Diffuser (.dfsr): Diffuser exports its Godot 4 scene (an export job), and the parts you pick become scenes of their own:
## each effect (GPUParticles3D), the world (WorldEnvironment, sky, lights), each mesh (the same mesh only once), and the
## whole scene with its AnimationPlayer. Rendered videos and pictures go through the media importer.

const Files := preload("../core/kei_files.gd")
const PROGRAM := "diffuser"
const EXTENSIONS := ["dfsr"]
const EFFECT_TYPES := ["GPUParticles3D", "CPUParticles3D", "GPUParticles2D", "CPUParticles2D", "FogVolume"]
const WORLD_TYPES := ["WorldEnvironment", "DirectionalLight3D", "OmniLight3D", "SpotLight3D", "LightmapGI", "VoxelGI", "ReflectionProbe"]
const MESH_TYPES := ["MeshInstance3D"]


static func info(path: String) -> Dictionary:
	var b := Files.read_zip_file(path, "project.json")
	var doc = JSON.parse_string(b.get_string_from_utf8()) if b.size() else null
	if typeof(doc) != TYPE_DICTIONARY or doc.get("format") != "diffuser-project":
		return {"error": "This is not a Diffuser project."}
	var counts := {"effects": 0, "world": 0, "meshes": 0}
	for n in doc.get("scene", {}).get("nodes", {}).values():
		var t := str(n.get("type", ""))
		if t in EFFECT_TYPES or t.begins_with("Fluid") or t.contains("Gas"):
			counts.effects += 1
		elif t in WORLD_TYPES:
			counts.world += 1
		elif t in MESH_TYPES:
			counts.meshes += 1
	return {"name": str(doc.get("name", path.get_file().get_basename())), "counts": counts,
		"summary": "%d effect(s), %d light(s)/environment node(s), %d mesh(es)" % [counts.effects, counts.world, counts.meshes]}


static func options(inf: Dictionary) -> Array:
	var c: Dictionary = inf.get("counts", {})
	return [
		{"key": "effects", "type": "check", "label": "Effects: each particle system as its own scene", "default": c.get("effects", 0) > 0},
		{"key": "world", "type": "check", "label": "World: environment, sky and lights as one scene", "default": true},
		{"key": "meshes", "type": "check", "label": "Meshes and characters: each as its own scene (the same mesh only once)", "default": false},
		{"key": "scene", "type": "check", "label": "The whole scene (with its animations)", "default": true},
	]


func run(ctx, path: String, opt: Dictionary, dest: String) -> Dictionary:
	var r: Dictionary = await ctx.run_job(PROGRAM, path, ["scene"])
	if not r.get("ok", false):
		return {"error": r.get("error", "Diffuser could not export the project.")}
	var it: Dictionary = r.items[0]
	var src: String = r.out.path_join(it.folder)
	var copied: Dictionary = ctx.install_tree(src, dest, dest, ["project.godot", "README - Diffuser export.txt"])
	await ctx.scan_and_wait()
	var scene_path := dest.path_join(str(it.main).get_file())
	await ctx.import_now(copied.files.filter(func(f): return f.get_extension() in ["glb", "png", "exr", "jpg", "webp"]))
	var packed = load(scene_path)
	if not packed is PackedScene:
		ctx.remove_job(r)
		return {"error": "Godot could not open the scene Diffuser exported (%s)." % scene_path}
	var root: Node = packed.instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
	var base := Files.safe_name(str(it.name), "diffuser")
	var items := []
	var files: Array = copied.files.duplicate()
	if opt.get("effects", true):
		for n in _top_level(root, EFFECT_TYPES):
			var p := dest.path_join("effects").path_join(Files.safe_name(n.name, "effect") + ".tscn")
			var e: Node = ctx.detach(n)
			if e is Node3D:
				e.position = Vector3.ZERO
			if ctx.save_scene(e, p):
				var id := "%s:effect:%s" % [it.id, n.name]
				ctx.registry.set_item(id, {"kind": "effect", "main": p, "files": [p], "source": path})
				items.append(id)
				files.append(p)
				ctx.say("Effect: " + p)
			e.free()
	if opt.get("world", true):
		var w := Node3D.new()
		w.name = base + "_world"
		for n in _top_level(root, WORLD_TYPES):
			var c: Node = ctx.detach(n)
			w.add_child(c)
			_set_owner(c, w)
		if w.get_child_count():
			var p := dest.path_join(base + "_world.tscn")
			if ctx.save_scene(w, p):
				var id: String = it.id + ":world"
				ctx.registry.set_item(id, {"kind": "world", "main": p, "files": [p], "source": path})
				items.append(id)
				files.append(p)
				ctx.say("World: " + p)
		w.free()
	if opt.get("meshes", false):
		for n in _top_level(root, MESH_TYPES):
			var mi := n as MeshInstance3D
			if mi.mesh == null:
				continue
			var h := _mesh_hash(mi)
			var have: String = ctx.registry.file_with_hash("mesh:" + h)
			var id := "%s:mesh:%s" % [it.id, n.name]
			if have != "":
				ctx.reused.append(have)
				ctx.registry.set_item(id, {"kind": "mesh", "main": have, "files": [have], "source": path, "shared": true})
				items.append(id)
				ctx.say("Mesh %s is already in the project: %s" % [n.name, have])
				continue
			var p := dest.path_join("meshes").path_join(Files.safe_name(n.name, "mesh") + ".tscn")
			var m: Node = ctx.detach(n)
			(m as Node3D).transform = Transform3D.IDENTITY
			if ctx.save_scene(m, p):
				ctx.registry.remember_hash("mesh:" + h, p)
				ctx.registry.set_item(id, {"kind": "mesh", "main": p, "files": [p], "source": path})
				items.append(id)
				files.append(p)
				ctx.say("Mesh: " + p)
			m.free()
	root.free()
	ctx.registry.set_item(it.id, {"kind": "scene", "main": scene_path, "files": files, "source": path})
	items.append(it.id)
	if not opt.get("scene", true):
		DirAccess.remove_absolute(Files.globalize(scene_path))
		ctx.registry.item(it.id)["main"] = ""
	else:
		ctx.say("Scene: " + scene_path)
	ctx.remove_job(r)
	return {"items": items, "main": scene_path if opt.get("scene", true) else ""}


## Nodes of these types that are not inside another one of them.
static func _top_level(root: Node, types: Array) -> Array:
	var out := []
	for n in root.find_children("*", "", true, true):
		if not n.get_class() in types:
			continue
		var p := n.get_parent()
		var inside := false
		while p and p != root:
			if p.get_class() in types:
				inside = true
				break
			p = p.get_parent()
		if not inside:
			out.append(n)
	return out


## After moving a detached scene root under `owner`: the root and everything it owned now belong to `owner`.
static func _set_owner(n: Node, owner: Node) -> void:
	var old := n
	for d in n.find_children("*", "", true, false):
		if d.owner == old:
			d.owner = owner
	n.owner = owner


static func _mesh_hash(mi: MeshInstance3D) -> String:
	var parts := PackedByteArray()
	var mesh := mi.mesh
	for s in mesh.get_surface_count():
		parts.append_array(var_to_bytes(mesh.surface_get_arrays(s)))
		var mat := mi.get_active_material(s)
		if mat:
			# the material's settings, not where it is saved (the same material sits in each imported scene)
			for prop in mat.get_property_list():
				if prop.usage & PROPERTY_USAGE_STORAGE and not prop.name in ["resource_path", "resource_local_to_scene", "resource_name"]:
					var v = mat.get(prop.name)
					parts.append_array((v.resource_path.get_file() if v is Resource else var_to_str(v)).to_utf8_buffer())
	return Files.sha256(parts)
