@tool
extends RefCounted
## File helpers: reading Kitchen project files, hashing, copying into res:// and fixing paths inside scenes.

const TEXT_RESOURCES := ["tscn", "tres", "gd", "gdshader", "gdshaderinc", "json", "txt", "md"]
const PATH_RESOURCES := ["tscn", "tres"]
const SCRIPT_RESOURCES := ["gd", "gdshader", "gdshaderinc"]


static func safe_name(s: String, fallback := "item") -> String:
	var out := ""
	for c in s.strip_edges():
		out += c if (c.is_valid_identifier() or c.is_valid_int() or c == "-") else "_"
	while out.contains("__"):
		out = out.replace("__", "_")
	out = out.trim_prefix("_").trim_suffix("_")
	return out if out != "" else fallback


static func globalize(p: String) -> String:
	return ProjectSettings.globalize_path(p) if p.begins_with("res://") or p.begins_with("user://") else p


static func ensure_dir(p: String) -> void:
	DirAccess.make_dir_recursive_absolute(globalize(p))


static func read_bytes(p: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(globalize(p))


static func read_text(p: String) -> String:
	return FileAccess.get_file_as_string(globalize(p))


static func write_bytes(p: String, data: PackedByteArray) -> bool:
	ensure_dir(p.get_base_dir())
	var f := FileAccess.open(globalize(p), FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(data)
	f.close()
	return true


static func write_text(p: String, text: String) -> bool:
	return write_bytes(p, text.to_utf8_buffer())


static func read_json(p: String, fallback = {}):
	if not FileAccess.file_exists(globalize(p)):
		return fallback
	var v = JSON.parse_string(read_text(p))
	return fallback if v == null else v


static func sha256(data: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(data)
	return h.finish().hex_encode()


static func mtime(p: String) -> int:
	return FileAccess.get_modified_time(globalize(p))


## Every file of a zip, name -> bytes (Pan, Spatula and Diffuser projects are zips).
static func read_zip(p: String) -> Dictionary:
	var out := {}
	var z := ZIPReader.new()
	if z.open(globalize(p)) != OK:
		return out
	for name in z.get_files():
		if not name.ends_with("/"):
			out[name] = z.read_file(name)
	z.close()
	return out


## One file of a zip, or an empty array.
static func read_zip_file(p: String, name: String) -> PackedByteArray:
	var z := ZIPReader.new()
	if z.open(globalize(p)) != OK:
		return PackedByteArray()
	var b := z.read_file(name) if z.file_exists(name) else PackedByteArray()
	z.close()
	return b


## A Whisk collection: a .wsk is gzip-compressed JSON ({format: "whisk", version, collection}).
static func read_wsk(p: String) -> Dictionary:
	var b := read_bytes(p)
	if b.size() > 2 and b[0] == 0x1f and b[1] == 0x8b:
		b = b.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP)
	var v = JSON.parse_string(b.get_string_from_utf8())
	if typeof(v) != TYPE_DICTIONARY:
		return {}
	return v.get("collection", v)


## Every file under a folder on disk, as paths relative to it ("a/b.png").
static func list_files(abs_dir: String, rel := "") -> Array:
	var out := []
	var d := DirAccess.open(abs_dir.path_join(rel))
	if d == null:
		return out
	d.include_hidden = false
	for f in d.get_files():
		out.append(rel.path_join(f) if rel != "" else f)
	for sub in d.get_directories():
		out.append_array(list_files(abs_dir, rel.path_join(sub) if rel != "" else sub))
	return out


## Fixes the paths a scene or script points to after its folder was copied into the project.
##  - paths starting with res:// were written for the root of an exported project (Diffuser): they move under `export_root`
##  - relative paths (Spatula) become res:// paths next to the file
##  - `remap` sends a path to the file that is already in the project (dedupe)
## uid="..." attributes are dropped: Godot finds the files by path and gives them new uids.
static func rewrite_paths(text: String, ext: String, file_dir: String, export_root: String, remap: Dictionary) -> String:
	if ext in PATH_RESOURCES:
		var lines := text.split("\n")
		var re_path := RegEx.create_from_string("path=\"([^\"]+)\"")
		var re_uid := RegEx.create_from_string(" uid=\"uid://[^\"]*\"")
		for i in lines.size():
			var l: String = lines[i]
			if not l.begins_with("[ext_resource"):
				continue
			l = re_uid.sub(l, "", true)
			var m := re_path.search(l)
			if m:
				l = l.replace(m.get_string(0), "path=\"%s\"" % _resolve(m.get_string(1), file_dir, export_root, remap))
			lines[i] = l
		return "\n".join(lines)
	if ext in SCRIPT_RESOURCES and export_root != "":
		var re := RegEx.create_from_string("\"(res://[^\"]*)\"")
		var out := ""
		var at := 0
		for m in re.search_all(text):
			out += text.substr(at, m.get_start(1) - at) + _resolve(m.get_string(1), file_dir, export_root, remap)
			at = m.get_end(1)
		return out + text.substr(at)
	return text


static func _resolve(p: String, file_dir: String, export_root: String, remap: Dictionary) -> String:
	var t := p
	if p.begins_with("res://"):
		if export_root != "" and not p.begins_with(export_root + "/"):
			t = export_root.path_join(p.substr(6))
	elif not p.contains("://"):
		t = file_dir.path_join(p).simplify_path()
		if not t.begins_with("res://"):
			t = "res://" + t.trim_prefix("res:/").trim_prefix("/")
	return remap.get(t, t)
