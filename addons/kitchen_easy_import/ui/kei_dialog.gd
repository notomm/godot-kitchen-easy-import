@tool
extends ConfirmationDialog
## The import dialog: what is in the file, the options of its program, and where it goes.

const Programs := preload("../core/kei_programs.gd")

var inf: Dictionary
var controls := {}
var dest_edit: LineEdit
var rows := {}


func setup(info: Dictionary, defaults: Dictionary, files: Array) -> void:
	inf = info
	var prog: String = info.program
	title = "Kitchen Easy Import – " + (Programs.NAMES.get(prog, "Rendered media") if prog != "media" else "Rendered media")
	ok_button_text = "Import"
	min_size = Vector2i(560, 0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	add_child(box)
	var head := Label.new()
	head.text = "%s\n%s" % [files[0].get_file() if files.size() == 1 else "%d files" % files.size(), info.get("summary", "")]
	box.add_child(head)
	if prog in ["whisk", "diffuser", "spatula", "ladle"]:
		var p := Programs.find(prog)
		var note := Label.new()
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		note.modulate = Color(1, 1, 1, 0.7)
		note.text = ("%s %s exports the files, so they are the same as its own Godot export." % [Programs.NAMES[prog], p.version]) if not p.is_empty() else \
			"%s was not found on this computer. Install Kitchen Suite and start %s once, or set its path in Editor Settings ▸ Kitchen Easy Import ▸ Programs." % [Programs.NAMES[prog], Programs.NAMES[prog]]
		box.add_child(note)
	box.add_child(HSeparator.new())
	for d in info.options:
		var row := VBoxContainer.new()
		rows[d.key] = {"row": row, "show_if": d.get("show_if", {})}
		var v = defaults.get(d.key, d.get("default"))
		match d.type:
			"check":
				var c := CheckBox.new()
				c.text = d.label
				c.button_pressed = bool(v)
				row.add_child(c)
				controls[d.key] = c
			"choice":
				var l := Label.new()
				l.text = d.label
				row.add_child(l)
				var ob := OptionButton.new()
				for i in d.choices.size():
					ob.add_item(d.choices[i].label, i)
					ob.set_item_metadata(i, d.choices[i].value)
					if d.choices[i].value == v:
						ob.select(i)
				ob.item_selected.connect(func(_i): _refresh())
				row.add_child(ob)
				controls[d.key] = ob
			"list":
				var l := Label.new()
				l.text = d.label
				row.add_child(l)
				var list := VBoxContainer.new()
				for ch in d.choices:
					var c := CheckBox.new()
					c.text = ch.label
					c.button_pressed = ch.value in v
					c.set_meta("value", ch.value)
					list.add_child(c)
				if d.choices.is_empty():
					var none := Label.new()
					none.text = "(none)"
					none.modulate = Color(1, 1, 1, 0.6)
					list.add_child(none)
				row.add_child(list)
				controls[d.key] = list
			"number":
				var h := HBoxContainer.new()
				var l := Label.new()
				l.text = d.label
				l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				h.add_child(l)
				var sb := SpinBox.new()
				sb.min_value = d.get("min", 0)
				sb.max_value = d.get("max", 1000)
				sb.value = float(v)
				h.add_child(sb)
				row.add_child(h)
				controls[d.key] = sb
		box.add_child(row)
	box.add_child(HSeparator.new())
	var dl := Label.new()
	dl.text = "Import into"
	box.add_child(dl)
	var h := HBoxContainer.new()
	dest_edit = LineEdit.new()
	dest_edit.text = info.dest
	dest_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(dest_edit)
	var browse := Button.new()
	browse.text = "…"
	browse.tooltip_text = "Choose a folder in the project"
	browse.pressed.connect(_browse)
	h.add_child(browse)
	box.add_child(h)
	_refresh()


func _refresh() -> void:
	var o := options()
	for k in rows:
		var cond: Dictionary = rows[k].show_if
		var vis := true
		for ck in cond:
			vis = vis and o.get(ck) == cond[ck]
		rows[k].row.visible = vis


func _browse() -> void:
	var fd := EditorFileDialog.new()
	fd.file_mode = EditorFileDialog.FILE_MODE_OPEN_DIR
	fd.access = EditorFileDialog.ACCESS_RESOURCES
	fd.current_dir = dest_edit.text if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(dest_edit.text)) else "res://"
	fd.dir_selected.connect(func(d): dest_edit.text = d; fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered_ratio(0.6)


func options() -> Dictionary:
	var o := {}
	for k in controls:
		var c = controls[k]
		if c is CheckBox:
			o[k] = c.button_pressed
		elif c is OptionButton:
			o[k] = c.get_item_metadata(c.selected) if c.selected >= 0 else ""
		elif c is SpinBox:
			o[k] = c.value
		elif c is VBoxContainer:
			var vals := []
			for b in c.get_children():
				if b is CheckBox and b.button_pressed:
					vals.append(b.get_meta("value"))
			o[k] = vals
	return o


func destination() -> String:
	var d := dest_edit.text.strip_edges().trim_suffix("/")
	return d if d.begins_with("res://") else "res://" + d.trim_prefix("/")
