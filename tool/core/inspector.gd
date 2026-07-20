class_name Inspector
extends VBoxContainer
## Builds an editing form for any Resource by reading get_property_list().
##
## This is the payoff of sharing the game's source through the junctions rather
## than mirroring its schema: there is no per-type form anywhere in this tool.
## ItemDefinition, SkillDefinition, QuestDefinition and EntropyConfig all render
## through here, and the day someone adds an @export to one of them the tool
## grows the field on its own -- including the right slider bounds, because
## @export_range's hint_string is readable at runtime.
##
## It deliberately reads PROPERTY_USAGE_EDITOR rather than a hand-kept list, and
## honours @export_group headers, so the tool's field order matches what the
## script author intended.

signal changed(property: StringName, value: Variant)

var _resource: Resource
var _building := false


func _init() -> void:
	add_theme_constant_override("separation", 6)


## Render `res`. Passing null clears the form.
func edit(res: Resource) -> void:
	_resource = res
	for c in get_children():
		c.queue_free()
	if res == null:
		return

	_building = true
	# Group headers arrive as their own entries, before the properties they
	# cover. Hold each one back until a field actually lands under it: Godot
	# emits a built-in "Resource" group (resource_path, resource_name, ...)
	# that every Resource carries, and since none of those are script variables
	# we would otherwise print a bare "RESOURCE" heading over nothing.
	# The list arrives as (measured, not assumed):
	#   CATEGORY RefCounted / CATEGORY Resource / GROUP Resource /
	#   resource_path... / CATEGORY item_definition.gd / item_id / GROUP Stats /...
	# so the built-in "Resource" group is still pending when the first script
	# variable shows up. A CATEGORY marks a new class's block and ends any group
	# left open by the previous one.
	var pending_group: String = ""
	for p in res.get_property_list():
		if p.usage & PROPERTY_USAGE_CATEGORY:
			pending_group = ""
			continue
		if p.usage & PROPERTY_USAGE_GROUP:
			pending_group = String(p.name)
			continue
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		if not (p.usage & PROPERTY_USAGE_EDITOR):
			continue
		var row := _row(p)
		if row == null:
			continue
		if not pending_group.is_empty():
			add_child(ToolTheme.heading(pending_group))
			pending_group = ""
		add_child(row)
	_building = false


## Named _apply rather than _set: Object already declares a virtual
## `_set(StringName, Variant) -> bool` and quietly overriding the engine's own
## property setter from a UI class is a trap.
func _apply(property: StringName, value: Variant) -> void:
	if _building or _resource == null:
		return
	_resource.set(property, value)
	changed.emit(property, value)


func _row(p: Dictionary) -> Control:
	var editor: Control = _editor_for(p)
	if editor == null:
		return null

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = String(p.name).capitalize()
	label.custom_minimum_size.x = 150
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	label.tooltip_text = "%s : %s" % [p.name, type_string(p.type)]
	row.add_child(label)
	editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(editor)
	return row


func _editor_for(p: Dictionary) -> Control:
	var name: StringName = p.name
	var value: Variant = _resource.get(name)

	match p.type:
		TYPE_BOOL:
			var cb := CheckBox.new()
			cb.button_pressed = value
			cb.toggled.connect(func(v: bool) -> void: _apply(name, v))
			return cb

		TYPE_INT:
			if p.hint == PROPERTY_HINT_ENUM:
				return _enum_editor(name, String(p.hint_string), value)
			return _number_editor(name, p, value, true)

		TYPE_FLOAT:
			return _number_editor(name, p, value, false)

		TYPE_STRING, TYPE_STRING_NAME:
			var is_name: bool = p.type == TYPE_STRING_NAME
			if p.hint == PROPERTY_HINT_MULTILINE_TEXT:
				var te := TextEdit.new()
				te.text = String(value)
				te.custom_minimum_size.y = 90
				te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
				te.text_changed.connect(func() -> void: _apply(name, te.text))
				return te
			var le := LineEdit.new()
			le.text = String(value)
			le.text_changed.connect(func(t: String) -> void:
				_apply(name, StringName(t) if is_name else t)
			)
			return le

		TYPE_OBJECT:
			return _object_editor(name, p, value)

		TYPE_DICTIONARY:
			return _dictionary_editor(name, value)

		TYPE_ARRAY:
			return _array_editor(name, value)

	return ToolTheme.dim_label("%s is not editable here (%s)" % [name, type_string(p.type)])


func _enum_editor(name: StringName, hint_string: String, value: int) -> Control:
	var ob := OptionButton.new()
	# hint_string looks like "MATERIAL:0,CONSUMABLE:1,WEAPON:2".
	for entry in hint_string.split(",", false):
		var label: String = entry.get_slice(":", 0)
		var id: int = int(entry.get_slice(":", 1)) if entry.contains(":") else ob.item_count
		ob.add_item(label.capitalize())
		ob.set_item_id(ob.item_count - 1, id)
	for i in ob.item_count:
		if ob.get_item_id(i) == value:
			ob.selected = i
			break
	ob.item_selected.connect(func(i: int) -> void: _apply(name, ob.get_item_id(i)))
	return ob


func _number_editor(name: StringName, p: Dictionary, value: Variant, is_int: bool) -> Control:
	var spin := SpinBox.new()
	spin.step = 1.0 if is_int else 0.001
	spin.allow_greater = true
	spin.allow_lesser = true
	spin.min_value = -99999.0
	spin.max_value = 99999.0

	var slider: HSlider = null
	if p.hint == PROPERTY_HINT_RANGE:
		# "0.0,0.75,0.01" -- the bounds the game's author already decided on.
		# Reading them instead of inventing our own is why an out-of-range value
		# is not reachable from this tool.
		var parts: PackedStringArray = String(p.hint_string).split(",")
		if parts.size() >= 2:
			spin.min_value = float(parts[0])
			spin.max_value = float(parts[1])
			spin.allow_greater = false
			spin.allow_lesser = false
		if parts.size() >= 3 and float(parts[2]) > 0.0:
			spin.step = float(parts[2])
		slider = HSlider.new()
		slider.min_value = spin.min_value
		slider.max_value = spin.max_value
		slider.step = spin.step
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	spin.value = float(value)
	spin.custom_minimum_size.x = 100
	spin.value_changed.connect(func(v: float) -> void:
		if slider != null and not is_equal_approx(slider.value, v):
			slider.set_value_no_signal(v)
		_apply(name, int(v) if is_int else v)
	)
	if slider == null:
		return spin

	slider.value = float(value)
	slider.value_changed.connect(func(v: float) -> void: spin.value = v)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.add_child(slider)
	box.add_child(spin)
	return box


func _object_editor(name: StringName, p: Dictionary, value: Variant) -> Control:
	var box := HBoxContainer.new()
	var le := LineEdit.new()
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.placeholder_text = "res:// path to a %s" % p.hint_string
	le.text = (value as Resource).resource_path if value != null else ""
	le.text_submitted.connect(func(t: String) -> void:
		if t.strip_edges().is_empty():
			_apply(name, null)
			return
		if not ResourceLoader.exists(t):
			le.add_theme_color_override("font_color", ToolTheme.ERR)
			return
		le.remove_theme_color_override("font_color")
		_apply(name, load(t))
	)
	box.add_child(le)

	var clear := Button.new()
	clear.text = "×"
	clear.tooltip_text = "Clear the reference (the property is then omitted from the .tres entirely)"
	clear.pressed.connect(func() -> void:
		le.text = ""
		_apply(name, null)
	)
	box.add_child(clear)
	return box


## Dictionaries carry no key-type information: `attribute_bonuses` and
## `Recipe.inputs` are both a bare `Dictionary`, but the first is keyed by
## Attributes.Id ints and the second by StringName item ids. Godot's untyped
## Dictionary hint cannot tell them apart, so the editor reads the type off the
## data instead.
##
## This started out assuming int keys, because attribute_bonuses was the only
## hand-authored dictionary in the game at the time. Recipes arrived and every
## key rendered as `0` -- and touching one would have written `0` over
## `&"scrap_plating"`. Assume nothing about a Dictionary's keys.
func _dictionary_editor(name: StringName, value: Dictionary) -> Control:
	var box := VBoxContainer.new()
	# Re-render from the resource: the dictionary captured here is stale the
	# moment a new one is set.
	var rebuild := func() -> void: edit(_resource)

	for k in value.keys():
		var row := HBoxContainer.new()
		var old_key: Variant = k
		row.add_child(_scalar_editor(k, func(nk: Variant) -> void:
			if nk == old_key or value.has(nk):
				return
			var d: Dictionary = value.duplicate()
			var kept: Variant = d[old_key]
			d.erase(old_key)
			d[nk] = kept
			_apply(name, d)
			rebuild.call()
		))
		row.add_child(_scalar_editor(value[k], func(nv: Variant) -> void:
			var d: Dictionary = value.duplicate()
			d[old_key] = nv
			_apply(name, d)
		))
		var del := Button.new()
		del.text = "×"
		del.pressed.connect(func() -> void:
			var d: Dictionary = value.duplicate()
			d.erase(old_key)
			_apply(name, d)
			rebuild.call()
		)
		row.add_child(del)
		box.add_child(row)

	var add_of := func(key: Variant, val: Variant) -> void:
		var d: Dictionary = value.duplicate()
		var k: Variant = key
		while d.has(k):
			k = (k + 1) if k is int else StringName(String(k) + "_")
		d[k] = val
		_apply(name, d)
		rebuild.call()

	if value.is_empty():
		# Nothing to infer from, and guessing wrong writes the wrong type into
		# the file. Ask instead.
		var row := HBoxContainer.new()
		var by_id := Button.new()
		by_id.text = "+ name key"
		by_id.tooltip_text = "e.g. Recipe.inputs, keyed by item id"
		by_id.pressed.connect(func() -> void: add_of.call(&"", 1))
		row.add_child(by_id)
		var by_int := Button.new()
		by_int.text = "+ number key"
		by_int.tooltip_text = "e.g. attribute_bonuses, keyed by Attributes.Id"
		by_int.pressed.connect(func() -> void: add_of.call(0, 1))
		row.add_child(by_int)
		box.add_child(row)
	else:
		var sample: Variant = value.keys()[0]
		var add := Button.new()
		add.text = "+ entry"
		add.pressed.connect(func() -> void:
			add_of.call(StringName("") if sample is StringName else (
					"" if sample is String else 0), value.values()[0])
		)
		box.add_child(add)
	return box


## A one-line editor matching the value's own type, for dictionary keys and
## values where the schema tells us nothing.
func _scalar_editor(v: Variant, on_change: Callable) -> Control:
	if v is int or v is float:
		var spin := SpinBox.new()
		spin.min_value = -9999
		spin.max_value = 9999
		spin.step = 1.0 if v is int else 0.01
		spin.value = float(v)
		spin.custom_minimum_size.x = 80
		var was_int: bool = v is int
		spin.value_changed.connect(func(nv: float) -> void:
			on_change.call(int(nv) if was_int else nv)
		)
		return spin
	var le := LineEdit.new()
	le.text = String(v)
	le.custom_minimum_size.x = 150
	var was_name: bool = v is StringName
	# text_submitted, not text_changed: rekeying on every keystroke would leave
	# a trail of half-typed keys in the dictionary.
	le.text_submitted.connect(func(t: String) -> void:
		on_change.call(StringName(t) if was_name else t)
	)
	return le


## Typed arrays of Resources (QuestDefinition.objectives) get a nested Inspector
## per element, so a quest's objectives are editable in place instead of being
## a dead "Array[Resource] (1)" label.
func _array_editor(name: StringName, value: Array) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)

	var is_resource_array: bool = value.is_typed() and value.get_typed_builtin() == TYPE_OBJECT
	if not is_resource_array:
		var le := LineEdit.new()
		le.text = ", ".join(value.map(func(v: Variant) -> String: return str(v)))
		le.placeholder_text = "comma separated"
		le.text_submitted.connect(func(t: String) -> void:
			var out := value.duplicate()
			out.clear()
			for part in t.split(",", false):
				out.append(part.strip_edges())
			_apply(name, out)
		)
		box.add_child(le)
		return box

	for i in value.size():
		var element: Resource = value[i]
		var frame := PanelContainer.new()
		var inner := VBoxContainer.new()
		frame.add_child(inner)

		var header := HBoxContainer.new()
		var title := Label.new()
		title.text = "%d. %s" % [i + 1, element.get_script().get_global_name() if element else "empty"]
		title.add_theme_color_override("font_color", ToolTheme.ACCENT)
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		header.add_child(title)
		var del := Button.new()
		del.text = "remove"
		var index := i
		del.pressed.connect(func() -> void:
			var out := value.duplicate()
			out.remove_at(index)
			_apply(name, out)
			edit(_resource)
		)
		header.add_child(del)
		inner.add_child(header)

		if element != null:
			var sub := Inspector.new()
			# Nested elements write straight into their own resource; bubble the
			# signal so the panel's "unsaved" state still notices.
			sub.changed.connect(func(_p: StringName, _v: Variant) -> void:
				changed.emit(name, value)
			)
			inner.add_child(sub)
			sub.edit(element)
		box.add_child(frame)

	var element_script: Script = _element_script(value)
	if element_script != null:
		var add := Button.new()
		add.text = "+ %s" % element_script.get_global_name()
		add.pressed.connect(func() -> void:
			var out := value.duplicate()
			out.append(element_script.new())
			_apply(name, out)
			edit(_resource)
		)
		box.add_child(add)
	return box


## What to instantiate when "+" is pressed. A typed array knows its script only
## when it already has one -- Array.get_typed_script() is empty for an untouched
## Array[QuestObjective] declared in a script, so fall back to an existing
## element.
func _element_script(value: Array) -> Script:
	var s: Variant = value.get_typed_script()
	if s != null:
		return s
	if value.size() > 0 and value[0] != null:
		return (value[0] as Resource).get_script()
	return null
