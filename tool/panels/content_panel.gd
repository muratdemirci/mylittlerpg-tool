class_name ContentPanel
extends HSplitContainer
## Browse and edit a directory of .tres files: items, skills, quests.
##
## One panel serves all three because the Inspector builds itself from the
## resource's own @export list and validation comes from the resource's own
## validate(). Adding a fourth content type is a line in main.gd, not a new
## screen.
##
## Saving goes through TresWriter, not ResourceSaver -- see the note at the top
## of tres_writer.gd for why that matters when writing into a live game repo.

var _dir: String
var _id_property: StringName
var _new_template: Callable

var _list: ItemList
var _inspector: Inspector
var _status: Label
var _validation: VBoxContainer
var _save_button: Button
var _title: Label

var _paths: PackedStringArray = []
var _current: Resource = null
var _current_path: String = ""
var _dirty := false


func _init(dir: String, id_property: StringName, new_template: Callable) -> void:
	_dir = dir
	_id_property = id_property
	_new_template = new_template
	split_offset = 260


func _ready() -> void:
	# --- left: the file list
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 240
	add_child(left)

	left.add_child(ToolTheme.heading(_dir.get_file()))
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_on_selected)
	left.add_child(_list)

	var buttons := HBoxContainer.new()
	var new_btn := Button.new()
	new_btn.text = "New"
	new_btn.pressed.connect(_on_new)
	buttons.add_child(new_btn)
	var dup := Button.new()
	dup.text = "Duplicate"
	dup.pressed.connect(_on_duplicate)
	buttons.add_child(dup)
	var reload := Button.new()
	reload.text = "Reload"
	reload.tooltip_text = "Re-read from disk, discarding unsaved edits"
	reload.pressed.connect(func() -> void: refresh())
	buttons.add_child(reload)
	left.add_child(buttons)

	# --- right: the editor
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)

	var header := HBoxContainer.new()
	_title = Label.new()
	_title.text = "nothing selected"
	_title.add_theme_color_override("font_color", ToolTheme.ACCENT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	_save_button = Button.new()
	_save_button.text = "Save"
	_save_button.disabled = true
	_save_button.pressed.connect(_on_save)
	header.add_child(_save_button)
	right.add_child(header)

	_validation = VBoxContainer.new()
	right.add_child(_validation)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)

	_inspector = Inspector.new()
	_inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector.changed.connect(_on_changed)
	scroll.add_child(_inspector)

	_status = ToolTheme.dim_label("")
	right.add_child(_status)

	refresh()


## Re-scan the directory. Selection is preserved by path when possible.
func refresh() -> void:
	var keep: String = _current_path
	_paths.clear()
	_list.clear()
	var dir := DirAccess.open(_dir)
	if dir == null:
		_say("cannot open %s" % _dir, ToolTheme.ERR)
		return
	var files: PackedStringArray = dir.get_files()
	files.sort()
	for f in files:
		if not f.ends_with(".tres"):
			continue
		var path: String = _dir.path_join(f)
		var res: Resource = load(path)
		if res == null:
			_list.add_item("%s  (failed to load)" % f)
			_list.set_item_custom_fg_color(_list.item_count - 1, ToolTheme.ERR)
			_paths.append(path)
			continue
		var label: String = String(res.get(_id_property))
		_list.add_item(label if not label.is_empty() else f)
		_paths.append(path)

	var index: int = Array(_paths).find(keep)
	if index < 0 and _paths.size() > 0:
		# Open on something rather than an empty form -- the first thing you want
		# on every visit is to see content, not to have to click for it.
		index = 0
	if index >= 0:
		_list.select(index)
		_show(load(_paths[index]), _paths[index])
	else:
		_show(null, "")


func _on_selected(index: int) -> void:
	if _dirty:
		# Losing edits silently would be worse than a clumsy warning.
		_say("discarded unsaved edits to %s" % _current_path.get_file(), ToolTheme.WARN)
	var path: String = _paths[index]
	_show(load(path), path)


func _show(res: Resource, path: String) -> void:
	_current = res
	_current_path = path
	_dirty = false
	_save_button.disabled = true
	_title.text = path.get_file() if res != null else "nothing selected"
	_inspector.edit(res)
	_revalidate()


func _on_changed(_property: StringName, _value: Variant) -> void:
	_dirty = true
	_save_button.disabled = false
	_title.text = "%s  *" % _current_path.get_file()
	_revalidate()


## The game ships the authoring rules; the tool reports them rather than
## inventing a second set that could disagree.
func _revalidate() -> void:
	for c in _validation.get_children():
		c.queue_free()
	if _current == null or not _current.has_method("validate"):
		return
	var errors: Array = _current.validate()
	for e in errors:
		var l := Label.new()
		l.text = "!  %s" % e
		l.add_theme_color_override("font_color", ToolTheme.WARN)
		l.add_theme_font_size_override("font_size", 11)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_validation.add_child(l)


func _on_save() -> void:
	if _current == null:
		return
	var errors: Array = _current.validate() if _current.has_method("validate") else []
	var err: Error = TresWriter.save_to(_current, _current_path)
	if err != OK:
		_say("save failed: %s" % error_string(err), ToolTheme.ERR)
		return
	_dirty = false
	_save_button.disabled = true
	_title.text = _current_path.get_file()
	# Saving an invalid resource is allowed -- work in progress is normal -- but
	# it should never be quiet about it.
	if errors.is_empty():
		_say("saved %s" % _current_path, ToolTheme.OK)
	else:
		_say("saved %s with %d validation problem(s)" % [_current_path, errors.size()], ToolTheme.WARN)
	refresh()


func _on_new() -> void:
	var res: Resource = _new_template.call()
	var id := "new_%s" % Time.get_ticks_msec()
	res.set(_id_property, StringName(id))
	var path: String = _dir.path_join("%s.tres" % id)
	var err: Error = TresWriter.save_to(res, path)
	if err != OK:
		_say("could not create %s: %s" % [path, error_string(err)], ToolTheme.ERR)
		return
	_current_path = path
	refresh()
	_say("created %s -- rename the id, then Save" % path.get_file(), ToolTheme.OK)


func _on_duplicate() -> void:
	if _current == null:
		return
	var copy: Resource = _current.duplicate(true)
	var id := "%s_copy" % String(_current.get(_id_property))
	copy.set(_id_property, StringName(id))
	var path: String = _dir.path_join("%s.tres" % id)
	if FileAccess.file_exists(path):
		_say("%s already exists" % path.get_file(), ToolTheme.ERR)
		return
	var err: Error = TresWriter.save_to(copy, path)
	if err != OK:
		_say("could not duplicate: %s" % error_string(err), ToolTheme.ERR)
		return
	_current_path = path
	refresh()
	_say("duplicated to %s" % path.get_file(), ToolTheme.OK)


func _say(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)
