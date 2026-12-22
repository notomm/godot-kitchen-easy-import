@tool
extends RefCounted
## What every importer needs: the registry, the job runner, copying into the project, waiting for Godot to import,
## saving scenes, and a log the dialog shows.

const Files := preload("kei_files.gd")
const Registry := preload("kei_registry.gd")
const Programs := preload("kei_programs.gd")

## Files that are shared rather than copied twice: models and their textures. Sounds are not: a kit keeps all of its folders.
const DEDUPE_EXT := ["glb", "gltf", "bin", "fbx", "png", "jpg", "jpeg", "webp", "exr", "hdr", "res"]

signal logged(line: String)

var registry := Registry.new()
var warnings: Array = []
var created: Array = []      # res:// files written in this import
var reused: Array = []       # res:// files that were already in the project (same contents)
var cancelled := false


func say(line: String) -> void:
	print("[Kitchen Easy Import] ", line)
	logged.emit(line)


func warn(line: String) -> void:
	warnings.append(line)
	say("⚠ " + line)


func tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


func wait(seconds: float) -> void:
	await tree().create_timer(seconds, true, false, true).timeout


static func default_root() -> String:
	var k := "kitchen_easy_import/default_folder"
	return str(ProjectSettings.get_setting(k, "res://kitchen")).trim_suffix("/")


static func default_dest(program: String, project_name: String) -> String:
	return default_root().path_join(program).path_join(Files.safe_name(project_name, program))


# ---------------------------------------------------------------- export jobs
## Runs the installed Kitchen program on `input` (see docs/EXPORT_JOBS.md in the Kitchen Suite repository).
## Returns the job's kitchen-export.json with "out" (the folder it wrote) added, or {ok: false, error}.
func run_job(program: String, input: String, what: Array, options := {}, timeout := 900) -> Dictionary:
	var p := Programs.find(program)
	if p.is_empty():
		return {"ok": false, "error": "%s was not found on this computer. Install Kitchen Suite and start %s once, or set its path in Editor Settings ▸ Kitchen Easy Import ▸ Programs." % [Programs.NAMES[program], Programs.NAMES[program]]}
	var stamp := "%s_%d_%d" % [program, Time.get_unix_time_from_system(), randi() % 100000]
	var dir := ProjectSettings.globalize_path("user://kitchen_easy_import/jobs").path_join(stamp)
	var out := dir.path_join("out")
	DirAccess.make_dir_recursive_absolute(out)
	var spec_path := dir.path_join("spec.json")
	Files.write_text(spec_path, JSON.stringify({"input": input, "out": out, "what": what, "options": options, "timeout": timeout}))
	var args: Array = p.args.duplicate()
	args.append("--kitchen-export=" + spec_path)
	say("%s is exporting %s (%s)…" % [Programs.NAMES[program], input.get_file(), ", ".join(what)])
	var pid := OS.create_process(p.exe, PackedStringArray(args))
	if pid <= 0:
		return {"ok": false, "error": "Could not start %s (%s)." % [Programs.NAMES[program], p.exe]}
	var started := Time.get_ticks_msec()
	var result := out.path_join("kitchen-export.json")
	while OS.is_process_running(pid):
		await wait(0.25)
		if cancelled:
			OS.kill(pid)
			return {"ok": false, "error": "Cancelled."}
		if Time.get_ticks_msec() - started > (timeout + 60) * 1000:
			OS.kill(pid)
			return {"ok": false, "error": "%s did not finish in time." % Programs.NAMES[program]}
	var r = Files.read_json(result, null)
	if typeof(r) != TYPE_DICTIONARY:
		return {"ok": false, "error": "%s stopped without exporting. Update Kitchen Suite (export jobs need 1.0.0-beta.3 or newer)." % Programs.NAMES[program]}
	r["out"] = out
	r["job_dir"] = dir
	for w in r.get("warnings", []):
		warn(str(w))
	return r


func remove_job(r: Dictionary) -> void:
	var d: String = r.get("job_dir", "")
	if d != "" and d.contains("kitchen_easy_import"):
		_rm_tree(d)


func _rm_tree(p: String) -> void:
	var d := DirAccess.open(p)
	if d == null:
		return
	for f in d.get_files():
		d.remove(f)
	for s in d.get_directories():
		_rm_tree(p.path_join(s))
	DirAccess.remove_absolute(p)


# ---------------------------------------------------------------- copying into the project
## Writes bytes to a res:// file unless the same contents are there already. With dedupe, a file whose contents are
## somewhere else in the project already is not copied: the returned path is that file.
func put_file(dest: String, data: PackedByteArray, dedupe := true) -> String:
	var h := Files.sha256(data)
	var ext := dest.get_extension().to_lower()
	if dedupe and ext in DEDUPE_EXT:
		var have := registry.file_with_hash(h)
		if have != "" and have != dest:
			reused.append(have)
			return have
	if FileAccess.file_exists(Files.globalize(dest)) and Files.sha256(Files.read_bytes(dest)) == h:
		reused.append(dest)
	else:
		Files.write_bytes(dest, data)
		created.append(dest)
	if ext in DEDUPE_EXT:
		registry.remember_hash(h, dest)
	return dest


## Copies a folder an export job wrote into the project and fixes the paths inside its scenes and scripts.
## export_root: where res:// paths of the export point to now (Diffuser exports a whole Godot project), or "".
## Returns { files: [res paths], map: {planned path: path in the project} }.
func install_tree(src_dir: String, dest_dir: String, export_root := "", skip := []) -> Dictionary:
	var rels := Files.list_files(src_dir)
	var remap := {}
	var files := []
	var texts := []
	for rel in rels:
		if rel in skip or rel.get_file() in skip:
			continue
		var planned := dest_dir.path_join(rel)
		if rel.get_extension().to_lower() in Files.TEXT_RESOURCES:
			texts.append(rel)
			continue
		var got := put_file(planned, FileAccess.get_file_as_bytes(src_dir.path_join(rel)))
		if got != planned:
			remap[planned] = got
		files.append(got)
	for rel in texts:
		var planned := dest_dir.path_join(rel)
		var text := FileAccess.get_file_as_string(src_dir.path_join(rel))
		text = Files.rewrite_paths(text, rel.get_extension().to_lower(), planned.get_base_dir(), export_root, remap)
		files.append(put_file(planned, text.to_utf8_buffer(), false))
	return {"files": files, "map": remap}


# ---------------------------------------------------------------- Godot's import
## Lets the editor find and import new files, and waits until it is done.
func scan_and_wait() -> void:
	if not Engine.is_editor_hint():
		return
	var efs := EditorInterface.get_resource_filesystem()
	await wait(0.1)
	efs.scan()
	await wait(0.2)
	var n := 0
	while efs.is_scanning() and n < 3000:
		await wait(0.1)
		n += 1
	await wait(0.2)


## Makes sure these files are imported now (a scene that uses them is built right after).
func import_now(paths: Array) -> void:
	if not Engine.is_editor_hint() or paths.is_empty():
		return
	var efs := EditorInterface.get_resource_filesystem()
	for p in paths:
		efs.update_file(p)
	var need := PackedStringArray()
	for p in paths:
		if not ResourceLoader.exists(p) or not FileAccess.file_exists(Files.globalize(p + ".import")):
			need.append(p)
	if need.size():
		efs.reimport_files(need)
	await wait(0.1)


## Saves `root` and everything it owns as a scene. Nodes of instanced scenes stay instances.
func save_scene(root: Node, path: String) -> bool:
	Files.ensure_dir(path.get_base_dir())
	var ps := PackedScene.new()
	if ps.pack(root) != OK:
		warn("Could not pack " + path)
		return false
	var existed := FileAccess.file_exists(Files.globalize(path))
	var err := ResourceSaver.save(ps, path)
	if err != OK:
		warn("Could not save %s (error %d)" % [path, err])
		return false
	if existed and Engine.is_editor_hint():
		var r := load(path)
		if r:
			r.take_over_path(path)
	created.append(path)
	return true


func save_resource(res: Resource, path: String) -> bool:
	Files.ensure_dir(path.get_base_dir())
	var err := ResourceSaver.save(res, path)
	if err != OK:
		warn("Could not save %s (error %d)" % [path, err])
		return false
	created.append(path)
	return true


## A copy of `node` with its children as the root of a new scene (owners set, instanced scenes kept as instances).
static func detach(node: Node) -> Node:
	var copy := node.duplicate(Node.DUPLICATE_SIGNALS | Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS | Node.DUPLICATE_USE_INSTANTIATION)
	_own(copy, copy, node, node.owner if node.owner else node)
	return copy


static func _own(root: Node, n: Node, orig: Node, scene_root: Node) -> void:
	for i in n.get_child_count():
		var c := n.get_child(i)
		var o := orig.get_child(i) if i < orig.get_child_count() else null
		if o and o.owner == scene_root:
			c.owner = root
			_own(root, c, o, scene_root)
		elif o == null:
			c.owner = root
