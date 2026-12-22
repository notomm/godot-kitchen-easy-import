@tool
extends RefCounted
## Pan: audio kits.
##  - a .pan project: the audio files inside it, and each kit it carries, folder by folder
##  - a kit folder made with Pan's Export kit… (a folder with sub-folders of sounds)
## Each folder of a kit can also become an AudioStreamRandomizer (plays one of its sounds at random, for variations).
## Pan doesn't need to be installed: Kitchen Easy Import reads these files itself.

const Files := preload("../core/kei_files.gd")
const Media := preload("kei_media.gd")
const PROGRAM := "pan"
const EXTENSIONS := ["pan"]
const GODOT_AUDIO := ["wav", "ogg", "mp3"]
const OTHER_AUDIO := ["flac", "opus", "oga", "m4a", "aif", "aiff", "aifc", "webm", "caf"]


static func info(path: String) -> Dictionary:
	if DirAccess.dir_exists_absolute(path):
		var n := 0
		for f in Files.list_files(path):
			if f.get_extension().to_lower() in GODOT_AUDIO + OTHER_AUDIO:
				n += 1
		return {"name": path.get_file(), "folder": true, "sounds": n, "summary": "kit folder with %d sound(s)" % n}
	var z := Files.read_zip(path)
	if not z.has("project.json"):
		return {"error": "This is not a Pan project."}
	var doc = JSON.parse_string((z["project.json"] as PackedByteArray).get_string_from_utf8())
	if typeof(doc) != TYPE_DICTIONARY or doc.get("format") != "pan-project":
		return {"error": "This is not a Pan project."}
	var kits := []
	for name in z:
		if name.begins_with("kits/") and name.ends_with(".zip"):
			kits.append(name)
	return {"name": str(doc.get("name", path.get_file().get_basename())), "assets": (doc.get("assets", {}) as Dictionary).size(), "kits": kits.size(),
		"summary": "%d audio file(s), %d kit(s)" % [(doc.get("assets", {}) as Dictionary).size(), kits.size()]}


static func options(inf: Dictionary) -> Array:
	var o := []
	if not inf.get("folder", false):
		o.append({"key": "assets", "type": "check", "label": "Audio files of the project", "default": true})
		o.append({"key": "kits", "type": "check", "label": "Audio kits inside the project", "default": true})
	o.append({"key": "randomizers", "type": "check", "label": "An AudioStreamRandomizer for each kit folder (variations)", "default": true})
	return o


func run(ctx, path: String, opt: Dictionary, dest: String) -> Dictionary:
	var items := []
	if DirAccess.dir_exists_absolute(path):
		var name := Files.safe_name(path.get_file(), "kit")
		var sounds := {}
		for rel in Files.list_files(path):
			sounds[rel] = FileAccess.get_file_as_bytes(path.path_join(rel))
		var id := "pan:kitfolder:" + name
		items.append(await _kit(ctx, id, sounds, dest, opt, path))
		return {"items": items, "main": dest}
	var z := Files.read_zip(path)
	var doc = JSON.parse_string((z["project.json"] as PackedByteArray).get_string_from_utf8())
	var pname := Files.safe_name(str(doc.get("name", "pan")), "pan")
	if opt.get("assets", true):
		var files := []
		var used := {}
		for aid in doc.get("assets", {}):
			var a: Dictionary = doc.assets[aid]
			var f: String = a.get("file", "")
			if not z.has(f):
				ctx.warn("Missing inside the project: " + str(a.get("name", f)))
				continue
			var n := _unique(used, Files.safe_name(str(a.get("name", aid)), "sound"))
			var p := await _audio(ctx, dest.path_join("audio").path_join(n + "." + f.get_extension().to_lower()), z[f])
			if p != "":
				files.append(p)
		var id := "pan:%s:audio" % pname
		ctx.registry.set_item(id, {"kind": "audio", "main": dest.path_join("audio"), "files": files, "source": path})
		items.append(id)
		ctx.say("Audio: %d file(s) in %s" % [files.size(), dest.path_join("audio")])
	if opt.get("kits", true):
		for name in z:
			if not (name.begins_with("kits/") and name.ends_with(".zip")):
				continue
			var tmp := ProjectSettings.globalize_path("user://kitchen_easy_import").path_join(name.get_file())
			Files.write_bytes(tmp, z[name])
			var kz := Files.read_zip(tmp)
			DirAccess.remove_absolute(tmp)
			if not kz.has("kit.json"):
				continue
			var kit = JSON.parse_string((kz["kit.json"] as PackedByteArray).get_string_from_utf8())
			var sounds := {}
			var synth := [0]
			_walk(kit.get("root", []), "", kz, sounds, synth)
			if synth[0] > 0:
				ctx.warn("Kit “%s”: %d sound(s) are made by Pan's synthesizer, not recorded. Export the kit from Pan (Export kit…) and import that folder to get them as audio files." % [kit.get("name", ""), synth[0]])
			var kname := Files.safe_name(str(kit.get("name", "kit")), "kit")
			items.append(await _kit(ctx, "pan:kit:" + str(kit.get("id", kname)), sounds, dest.path_join("kits").path_join(kname), opt, path))
	await ctx.scan_and_wait()
	return {"items": items, "main": dest}


static func _walk(nodes: Array, prefix: String, kz: Dictionary, sounds: Dictionary, synth: Array) -> void:
	for n in nodes:
		if n.get("type") == "folder":
			_walk(n.get("children", []), prefix.path_join(Files.safe_name(str(n.get("name", "folder")), "folder")) if prefix != "" else Files.safe_name(str(n.get("name", "folder")), "folder"), kz, sounds, synth)
		elif n.get("type") == "sound":
			var s: Dictionary = n.get("sound", {})
			var m := "media/" + str(s.get("media", ""))
			if s.get("kind") == "audio" and kz.has(m):
				var nm := Files.safe_name(str(n.get("name", "sound")), "sound") + "." + m.get_extension()
				sounds[prefix.path_join(nm) if prefix != "" else nm] = kz[m]
			else:
				synth[0] += 1


## Copies the sounds of a kit (relative path -> bytes) and makes the randomizers.
func _kit(ctx, id: String, sounds: Dictionary, dest: String, opt: Dictionary, source: String) -> String:
	var files := []
	var by_folder := {}
	for rel in sounds:
		if not rel.get_extension().to_lower() in GODOT_AUDIO + OTHER_AUDIO:
			continue
		var p := await _audio(ctx, dest.path_join(rel), sounds[rel])
		if p == "":
			continue
		files.append(p)
		var folder: String = rel.get_base_dir()
		if not by_folder.has(folder):
			by_folder[folder] = []
		by_folder[folder].append(p)
	if opt.get("randomizers", true) and not by_folder.is_empty():
		await ctx.scan_and_wait()
		for folder in by_folder:
			var r := AudioStreamRandomizer.new()
			for p in by_folder[folder]:
				var s = load(p)
				if s is AudioStream:
					r.add_stream(-1, s)
			if r.streams_count == 0:
				continue
			var nm := Files.safe_name(folder.get_file() if folder != "" else dest.get_file(), "kit")
			var rp := dest.path_join(folder).path_join(nm + "_random.tres")
			if ctx.save_resource(r, rp):
				files.append(rp)
	ctx.registry.set_item(id, {"kind": "audio-kit", "main": dest, "files": files, "source": source})
	ctx.say("Audio kit: %d sound(s) in %s" % [files.size(), dest])
	return id


## One audio file into the project. Formats Godot can't open are converted to .ogg with FFmpeg when it is installed.
static func _audio(ctx, dest: String, data: PackedByteArray) -> String:
	var ext := dest.get_extension().to_lower()
	if ext in GODOT_AUDIO:
		return ctx.put_file(dest, data)
	var tmp := ProjectSettings.globalize_path("user://kitchen_easy_import").path_join("in." + ext)
	Files.write_bytes(tmp, data)
	var out := dest.get_basename() + ".ogg"
	Files.ensure_dir(out.get_base_dir())
	if Media.ffmpeg(["-y", "-i", tmp, "-c:a", "libvorbis", "-q:a", "6", Files.globalize(out)]):
		ctx.created.append(out)
		DirAccess.remove_absolute(tmp)
		return out
	DirAccess.remove_absolute(tmp)
	ctx.warn("%s: Godot can't play .%s files. Install FFmpeg to convert them, or export WAV from Pan." % [dest.get_file(), ext])
	return ""


static func _unique(used: Dictionary, n: String) -> String:
	var k := n
	var i := 2
	while used.has(k.to_lower()):
		k = "%s_%d" % [n, i]
		i += 1
	used[k.to_lower()] = true
	return k
