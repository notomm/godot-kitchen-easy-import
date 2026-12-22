@tool
extends RefCounted
## res://kitchen/.kitchen_registry.json: what came from where.
##  sources: the project files that were imported (where they were, when, with which options, which items they gave)
##  items:   each imported thing by its stable id (from the Kitchen program), with the files it became in the project
##  hashes:  file contents already in the project, so the same mesh, character or sound is not copied twice
## A re-import of the same file writes over its own items. A file that moved is found again by its items' ids (relink).

const Files := preload("kei_files.gd")
const PATH := "res://kitchen/.kitchen_registry.json"

var data := {}


func _init() -> void:
	load_file()


func load_file() -> void:
	var d = Files.read_json(PATH, {})
	data = d if typeof(d) == TYPE_DICTIONARY else {}
	data["format"] = "kitchen-registry"
	data["version"] = 1
	for k in ["sources", "items", "hashes"]:
		if typeof(data.get(k)) != TYPE_DICTIONARY:
			data[k] = {}


func save() -> void:
	Files.write_text(PATH, JSON.stringify(data, "\t", true))


func source(path: String) -> Dictionary:
	return data.sources.get(path, {})


func item(id: String) -> Dictionary:
	return data.items.get(id, {})


## The file already in the project with these contents (and still there), or "".
func file_with_hash(h: String) -> String:
	var p: String = data.hashes.get(h, "")
	if p != "" and FileAccess.file_exists(Files.globalize(p)):
		return p
	if p != "":
		data.hashes.erase(h)
	return ""


func remember_hash(h: String, p: String) -> void:
	if file_with_hash(h) == "":
		data.hashes[h] = p


func set_item(id: String, info: Dictionary) -> void:
	data.items[id] = info


func set_source(path: String, info: Dictionary) -> void:
	data.sources[path] = info


## A project that was imported from another place before: same program, and it gave items with the same ids.
func moved_source(path: String, program: String, item_ids: Array) -> String:
	if data.sources.has(path):
		return ""
	for p in data.sources:
		var s: Dictionary = data.sources[p]
		if s.get("program") != program or FileAccess.file_exists(p):
			continue
		for id in item_ids:
			if id in s.get("items", []):
				return p
	return ""


func relink(old_path: String, new_path: String) -> void:
	if not data.sources.has(old_path) or old_path == new_path:
		return
	data.sources[new_path] = data.sources[old_path]
	data.sources.erase(old_path)
	for id in data.items:
		if data.items[id].get("source") == old_path:
			data.items[id]["source"] = new_path


## Imported files whose source changed since (newer on disk) or is missing.
func changed_sources() -> Dictionary:
	var changed := []
	var missing := []
	for p in data.sources:
		if not FileAccess.file_exists(p) and not DirAccess.dir_exists_absolute(p):
			missing.append(p)
		elif Files.mtime(p) > int(data.sources[p].get("mtime", 0)):
			changed.append(p)
	return {"changed": changed, "missing": missing}
