@tool
extends RefCounted
## Rendered videos and pictures from Spatula and Diffuser.
##  - videos: Godot's VideoStreamPlayer plays Ogg Theora (.ogv). Other videos (.mp4, .webm, .mov, .mkv) are converted
##    with FFmpeg when it is installed. Each video also gets a small scene with a VideoStreamPlayer.
##  - pictures: copied as they are. Numbered pictures (smoke_0001.png, smoke_0002.png, …) become one SpriteFrames
##    animation, ready for an AnimatedSprite2D or AnimatedSprite3D.

const Files := preload("../core/kei_files.gd")
const PROGRAM := "media"
const VIDEO := ["ogv", "mp4", "webm", "mov", "mkv", "avi", "m4v"]
const PICTURE := ["png", "jpg", "jpeg", "webp", "exr", "hdr", "tga", "bmp"]
const EXTENSIONS := VIDEO + PICTURE


static func info_many(paths: Array) -> Dictionary:
	var v := paths.filter(func(p): return p.get_extension().to_lower() in VIDEO).size()
	var seqs := sequences(paths.filter(func(p): return p.get_extension().to_lower() in PICTURE))
	var singles := 0
	var in_seq := 0
	for k in seqs:
		if seqs[k].size() > 1:
			in_seq += 1
		else:
			singles += 1
	return {"name": paths[0].get_base_dir().get_file() if paths.size() else "media", "videos": v, "sequences": in_seq, "pictures": singles,
		"summary": "%d video(s), %d picture sequence(s), %d picture(s)" % [v, in_seq, singles]}


static func options(inf: Dictionary) -> Array:
	return [
		{"key": "program", "type": "choice", "label": "Rendered with", "default": "spatula", "choices": [{"value": "spatula", "label": "Spatula"}, {"value": "diffuser", "label": "Diffuser"}]},
		{"key": "player", "type": "check", "label": "A scene with a VideoStreamPlayer for each video", "default": true},
		{"key": "frames", "type": "check", "label": "Numbered pictures become one SpriteFrames animation", "default": true},
		{"key": "fps", "type": "number", "label": "Frames per second of picture sequences", "default": 24, "min": 1, "max": 120},
	]


## Groups numbered pictures: "smoke_0001.png" … → {"smoke_": [paths sorted]}; other pictures stand alone.
static func sequences(paths: Array) -> Dictionary:
	var re := RegEx.create_from_string("^(.*?)(\\d+)$")
	var out := {}
	for p in paths:
		var b: String = p.get_file().get_basename()
		var m := re.search(b)
		var key: String = (p.get_base_dir().path_join(m.get_string(1)) + "#" + p.get_extension()) if m else p
		if not out.has(key):
			out[key] = []
		out[key].append(p)
	for k in out.keys():
		out[k].sort_custom(func(a, b): return a.naturalnocasecmp_to(b) < 0)
		if out[k].size() == 1 and k.contains("#"):
			out[out[k][0]] = out[k]
			out.erase(k)
	return out


static func ffmpeg_path() -> String:
	var out := []
	for exe in ["ffmpeg", "ffmpeg.exe"]:
		if OS.execute(exe, ["-version"], out, true) == 0:
			return exe
	return ""


static func ffmpeg(args: Array) -> bool:
	var exe := ffmpeg_path()
	if exe == "":
		return false
	var out := []
	return OS.execute(exe, PackedStringArray(["-hide_banner", "-loglevel", "error"] + args), out, true) == 0


func run_many(ctx, paths: Array, opt: Dictionary, dest: String) -> Dictionary:
	var items := []
	var videos := paths.filter(func(p): return p.get_extension().to_lower() in VIDEO)
	var pics := paths.filter(func(p): return p.get_extension().to_lower() in PICTURE)
	for v in videos:
		var name := Files.safe_name(v.get_file().get_basename(), "video")
		var target := dest.path_join("videos").path_join(name + ".ogv")
		var ok := false
		if v.get_extension().to_lower() == "ogv":
			ctx.put_file(target, FileAccess.get_file_as_bytes(v))
			ok = true
		else:
			ctx.say("Converting %s to Ogg Theora…" % v.get_file())
			Files.ensure_dir(target.get_base_dir())
			ok = ffmpeg(["-y", "-i", v, "-c:v", "libtheora", "-q:v", "8", "-c:a", "libvorbis", "-q:a", "5", Files.globalize(target)])
			if ok:
				ctx.created.append(target)
			else:
				target = dest.path_join("videos").path_join(v.get_file())
				ctx.put_file(target, FileAccess.get_file_as_bytes(v))
				ctx.warn("%s: Godot only plays .ogv videos. Install FFmpeg (ffmpeg.org) and import it again, or render it as .ogv. The file was copied as it is." % v.get_file())
		var id := "media:video:%s" % v
		var files := [target]
		if ok and opt.get("player", true):
			await ctx.scan_and_wait()
			var stream = load(target)
			if stream is VideoStream:
				var root := VideoStreamPlayer.new()
				root.name = name
				root.stream = stream
				root.autoplay = true
				root.expand = true
				var sp := dest.path_join("videos").path_join(name + ".tscn")
				if ctx.save_scene(root, sp):
					files.append(sp)
				root.free()
		ctx.registry.set_item(id, {"kind": "video", "main": files[-1], "files": files, "source": v})
		items.append(id)
		ctx.say("Video: " + files[-1])
	var seqs := sequences(pics)
	for key in seqs:
		var list: Array = seqs[key]
		var copied := []
		for p in list:
			var sub := "pictures" if list.size() == 1 else "pictures".path_join(Files.safe_name(key.get_file().get_slice("#", 0), "frames"))
			copied.append(ctx.put_file(dest.path_join(sub).path_join(p.get_file()), FileAccess.get_file_as_bytes(p)))
		var id := "media:picture:%s" % key
		var main: String = copied[0]
		if list.size() > 1 and opt.get("frames", true):
			await ctx.scan_and_wait()
			await ctx.import_now(copied)
			var sf := SpriteFrames.new()
			sf.set_animation_speed("default", float(opt.get("fps", 24)))
			sf.set_animation_loop("default", true)
			for p in copied:
				var t = load(p)
				if t is Texture2D:
					sf.add_frame("default", t)
			main = copied[0].get_base_dir().path_join(copied[0].get_base_dir().get_file() + "_frames.tres")
			ctx.save_resource(sf, main)
			copied.append(main)
		ctx.registry.set_item(id, {"kind": "pictures" if list.size() > 1 else "picture", "main": main, "files": copied, "source": list[0]})
		items.append(id)
		ctx.say(("Picture sequence (%d frames): " % list.size() if list.size() > 1 else "Picture: ") + main)
	await ctx.scan_and_wait()
	return {"items": items, "main": dest}
