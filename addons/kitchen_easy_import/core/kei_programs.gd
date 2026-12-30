@tool
extends RefCounted
## Finds the Kitchen programs installed on this computer.
## Every Kitchen program writes <app data>/Kitchen/apps/<id>.json when it starts, with the path of its executable ("exe").
## Editor Settings ▸ Kitchen Easy Import ▸ Programs can point to a program by hand (and add command-line arguments).

const Files := preload("kei_files.gd")
const IDS := ["whisk", "diffuser", "spatula", "ladle", "pan"]
const NAMES := {"whisk": "Whisk", "diffuser": "Diffuser", "spatula": "Spatula", "ladle": "Ladle", "pan": "Pan"}
const SETTING := "kitchen_easy_import/programs/"


static func app_data_root() -> String:
	match OS.get_name():
		"Windows":
			var a := OS.get_environment("APPDATA")
			return a if a != "" else OS.get_environment("USERPROFILE").path_join("AppData/Roaming")
		"macOS":
			return OS.get_environment("HOME").path_join("Library/Application Support")
		_:
			var x := OS.get_environment("XDG_CONFIG_HOME")
			return x if x != "" else OS.get_environment("HOME").path_join(".config")


static func hub_entry(id: String) -> Dictionary:
	var p := app_data_root().path_join("Kitchen/apps/%s.json" % id)
	var v = Files.read_json(p, {})
	return v if typeof(v) == TYPE_DICTIONARY else {}


static func add_settings() -> void:
	var es := EditorInterface.get_editor_settings()
	for id in IDS:
		for suffix in ["", "_args"]:
			var key: String = SETTING + id + suffix
			if not es.has_setting(key):
				es.set_setting(key, "")
			es.set_initial_value(key, "", false)
			es.add_property_info({"name": key, "type": TYPE_STRING,
				"hint": PROPERTY_HINT_GLOBAL_FILE if suffix == "" else PROPERTY_HINT_NONE})


static func _setting(key: String) -> String:
	if not Engine.is_editor_hint():
		return ""
	var es := EditorInterface.get_editor_settings()
	return str(es.get_setting(key)) if es.has_setting(key) else ""


## { exe, args, version, from } or {} when the program is not found.
static func find(id: String) -> Dictionary:
	var manual := _setting(SETTING + id).strip_edges()
	var extra := _setting(SETTING + id + "_args").strip_edges()
	var args := Array(extra.split(" ", false)) if extra != "" else []
	if manual != "":
		return {"exe": _runnable(manual), "args": args, "version": "", "from": "Editor Settings"}
	var e := hub_entry(id)
	var exe := str(e.get("exe", ""))
	if exe != "" and (FileAccess.file_exists(exe) or DirAccess.dir_exists_absolute(exe)):
		return {"exe": _runnable(exe), "args": args, "version": str(e.get("version", "")), "from": "Kitchen"}
	return {}


## A macOS .app bundle runs through the executable inside it.
static func _runnable(exe: String) -> String:
	if exe.ends_with(".app") and DirAccess.dir_exists_absolute(exe):
		var d := DirAccess.open(exe.path_join("Contents/MacOS"))
		if d:
			for f in d.get_files():
				return exe.path_join("Contents/MacOS").path_join(f)
	return exe


static func describe() -> String:
	var lines := []
	for id in IDS:
		if id == "pan":
			lines.append("Pan: not needed (Kitchen Easy Import reads .pan files itself)")
			continue
		var f := find(id)
		lines.append("%s: %s" % [NAMES[id], ("%s %s (%s)" % [f.exe, f.version, f.from]) if not f.is_empty() else "not found"])
	return "\n".join(lines)
