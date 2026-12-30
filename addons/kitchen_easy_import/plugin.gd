@tool
extends EditorPlugin
## Kitchen Easy Import: Project ▸ Tools ▸ Kitchen Easy Import.

const Files := preload("core/kei_files.gd")
const Programs := preload("core/kei_programs.gd")
const Context := preload("core/kei_context.gd")
const Import := preload("core/kei_import.gd")
const Dialog := preload("ui/kei_dialog.gd")

enum { IMPORT_FILES, IMPORT_KIT_FOLDER, REIMPORT, RELINK, PROGRAMS }
const MENU := "Kitchen Easy Import"
const FILTERS := ["*.wsk ; Whisk collections", "*.dfsr ; Diffuser projects", "*.spat ; Spatula projects", "*.ladl ; Ladle projects", "*.pan ; Pan projects",
	"*.ogv, *.mp4, *.webm, *.mov, *.mkv ; Rendered videos", "*.png, *.jpg, *.jpeg, *.webp, *.exr ; Rendered pictures"]

var menu: PopupMenu
var queue: Array = []
var busy := false


func _enter_tree() -> void:
	Programs.add_settings()
	var k := "kitchen_easy_import/default_folder"
	if not ProjectSettings.has_setting(k):
		ProjectSettings.set_setting(k, "res://kitchen")
	ProjectSettings.set_initial_value(k, "res://kitchen")
	ProjectSettings.add_property_info({"name": k, "type": TYPE_STRING, "hint": PROPERTY_HINT_DIR})
	menu = PopupMenu.new()
	menu.add_item("Import Kitchen files…", IMPORT_FILES)
	menu.add_item("Import a Pan kit folder…", IMPORT_KIT_FOLDER)
	menu.add_separator()
	menu.add_item("Re-import changed files", REIMPORT)
	menu.add_item("Find moved files…", RELINK)
	menu.add_separator()
	menu.add_item("Where are the Kitchen programs?", PROGRAMS)
	menu.id_pressed.connect(_on_menu)
	add_tool_submenu_item(MENU, menu)
	var test := OS.get_environment("KEI_TEST")
	if test != "":
		_run_test.call_deferred(test)


func _exit_tree() -> void:
	remove_tool_menu_item(MENU)


func _on_menu(id: int) -> void:
	match id:
		IMPORT_FILES: _pick(EditorFileDialog.FILE_MODE_OPEN_FILES)
		IMPORT_KIT_FOLDER: _pick(EditorFileDialog.FILE_MODE_OPEN_DIR)
		REIMPORT: _reimport_changed()
		RELINK: _relink()
		PROGRAMS: _message("Kitchen programs", Programs.describe() + "\n\nKitchen Easy Import finds them through Kitchen Suite (each program registers itself when it starts). You can also set them in Editor Settings ▸ Kitchen Easy Import ▸ Programs.")


func _pick(mode: int) -> void:
	var fd := EditorFileDialog.new()
	fd.file_mode = mode
	fd.access = EditorFileDialog.ACCESS_FILESYSTEM
	fd.title = "Import a Pan kit folder" if mode == EditorFileDialog.FILE_MODE_OPEN_DIR else "Import Kitchen files"
	if mode != EditorFileDialog.FILE_MODE_OPEN_DIR:
		fd.add_filter("*.wsk, *.dfsr, *.spat, *.ladl, *.pan, *.ogv, *.mp4, *.webm, *.mov, *.mkv, *.png, *.jpg, *.jpeg, *.webp, *.exr", "All Kitchen files")
		for f in FILTERS:
			fd.add_filter(f.get_slice(" ; ", 0), f.get_slice(" ; ", 1))
	fd.files_selected.connect(func(p): _enqueue(Array(p)); fd.queue_free())
	fd.dir_selected.connect(func(d): _enqueue([d]); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	EditorInterface.get_base_control().add_child(fd)
	fd.popup_file_dialog()


## Each project on its own; the videos and pictures together.
func _enqueue(paths: Array) -> void:
	var media := []
	for p in paths:
		var prog := Import.program_for(p)
		if prog == "media":
			media.append(p)
		elif prog != "":
			queue.append([p])
		else:
			push_warning("Kitchen Easy Import: skipped " + p)
	if media.size():
		queue.append(media)
	_next()


func _next() -> void:
	if busy or queue.is_empty():
		return
	var paths: Array = queue.pop_front()
	var inf := Import.describe(paths)
	if inf.has("error"):
		_message("Kitchen Easy Import", "%s\n\n%s" % [paths[0].get_file(), inf.error])
		_next.call_deferred()
		return
	var dlg := Dialog.new()
	dlg.setup(inf, Import.defaults(inf.options, inf.previous), paths)
	dlg.confirmed.connect(func():
		var o := dlg.options()
		var d := dlg.destination()
		dlg.queue_free()
		_run(paths, o, d))
	dlg.canceled.connect(func(): dlg.queue_free(); _next.call_deferred())
	EditorInterface.get_base_control().add_child(dlg)
	dlg.popup_centered()


func _run(paths: Array, opt: Dictionary, dest: String) -> Dictionary:
	busy = true
	var ctx := Context.new()
	var win := AcceptDialog.new()
	win.title = "Kitchen Easy Import"
	win.ok_button_text = "Cancel"
	win.min_size = Vector2i(560, 320)
	var console := RichTextLabel.new()
	console.scroll_following = true
	console.size_flags_vertical = Control.SIZE_EXPAND_FILL
	console.custom_minimum_size = Vector2(540, 260)
	win.add_child(console)
	ctx.logged.connect(func(l): console.append_text(l + "\n"))
	win.confirmed.connect(func(): ctx.cancelled = true)
	EditorInterface.get_base_control().add_child(win)
	win.popup_centered()
	var r: Dictionary = await Import.run(ctx, paths, opt, dest)
	win.ok_button_text = "Close"
	win.confirmed.disconnect(win.confirmed.get_connections()[0].callable)
	win.confirmed.connect(win.queue_free)
	if r.ok:
		console.append_text("\n[b]Done.[/b] %d new file(s), %d already in the project.%s\n" % [r.created.size(), r.reused.size(), (" %d warning(s) above." % r.warnings.size()) if r.warnings.size() else ""])
		if r.main != "" and r.main.begins_with("res://"):
			EditorInterface.get_file_system_dock().navigate_to_path(r.main)
	else:
		console.append_text("\n[color=#ff8080]%s[/color]\n" % r.error)
	busy = false
	_next.call_deferred()
	return r


func _reimport_changed() -> void:
	var reg := preload("core/kei_registry.gd").new()
	var c := reg.changed_sources()
	if c.changed.is_empty():
		_message("Kitchen Easy Import", "Every imported file is up to date." + ("\n\n%d file(s) are missing: use Find moved files…" % c.missing.size() if c.missing.size() else ""))
		return
	for p in c.changed:
		var s := reg.source(p)
		var ctx := Context.new()
		busy = true
		var r: Dictionary = await Import.run(ctx, [p], s.get("options", {}), s.get("dest", ""))
		busy = false
		print("[Kitchen Easy Import] ", p.get_file(), ": ", "updated" if r.ok else r.error)
	_message("Kitchen Easy Import", "Re-imported %d file(s)." % c.changed.size())


func _relink() -> void:
	var reg := preload("core/kei_registry.gd").new()
	var missing: Array = reg.changed_sources().missing
	if missing.is_empty():
		_message("Kitchen Easy Import", "No imported file is missing.")
		return
	var old: String = missing[0]
	var fd := EditorFileDialog.new()
	fd.access = EditorFileDialog.ACCESS_FILESYSTEM
	fd.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE if old.get_extension() != "" else EditorFileDialog.FILE_MODE_OPEN_DIR
	fd.title = "Where is %s now?" % old.get_file()
	if old.get_extension() != "":
		fd.add_filter("*." + old.get_extension())
	var done := func(p: String):
		fd.queue_free()
		reg.relink(old, p)
		reg.save()
		var s := reg.source(p)
		await Import.run(Context.new(), [p], s.get("options", {}), s.get("dest", ""))
		if missing.size() > 1:
			_relink.call_deferred()
	fd.file_selected.connect(done)
	fd.dir_selected.connect(done)
	fd.canceled.connect(fd.queue_free)
	EditorInterface.get_base_control().add_child(fd)
	fd.popup_file_dialog()


func _message(t: String, text: String) -> void:
	var a := AcceptDialog.new()
	a.title = t
	a.dialog_text = text
	a.confirmed.connect(a.queue_free)
	a.canceled.connect(a.queue_free)
	EditorInterface.get_base_control().add_child(a)
	a.popup_centered()


## Automated test: KEI_TEST=<script> runs it with this plugin and quits (see tests/ in the repository).
func _run_test(script_path: String) -> void:
	await get_tree().create_timer(1.0).timeout
	var scr = load(script_path)
	if scr == null:
		get_tree().quit(3)
		return
	var t = scr.new()
	var code: int = await t.run(self)
	get_tree().quit(code)
