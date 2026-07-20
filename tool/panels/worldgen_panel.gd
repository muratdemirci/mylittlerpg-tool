class_name WorldgenPanel
extends HSplitContainer
## Live terrain studio: drag a noise parameter, see the dust redraw.
##
## It drives the game's real TerrainGenerator rather than a copy. That class is
## pure -- no autoloads, no scene tree, explicitly thread-safe -- so what you
## see here is byte-identical to what the game will build from the same seed.
## The fingerprint readout is the proof: it is the same SHA the game computes.
##
## Persisting a tuning session is the awkward part, and honestly so: the
## generator's parameters are plain `var`s with hardcoded defaults, not
## @exports on a Resource. There is nothing to write a .tres to. So "Apply to
## game" edits the defaults in scripts/worldgen/terrain_generator.gd directly.
## See _apply_to_game() -- it is deliberately narrow about what it will touch.

const GENERATOR_PATH := "res://scripts/worldgen/terrain_generator.gd"

## The tunables, matched to the `var` declarations in terrain_generator.gd.
## Ranges are the tool's own judgement -- the generator declares none.
const PARAMS := [
	{"name": "dune_amplitude", "min": 0.0, "max": 12.0, "step": 0.05},
	{"name": "dune_frequency", "min": 0.001, "max": 0.06, "step": 0.001},
	{"name": "ridge_amplitude", "min": 0.0, "max": 24.0, "step": 0.05},
	{"name": "ridge_frequency", "min": 0.0005, "max": 0.03, "step": 0.0005},
	{"name": "detail_amplitude", "min": 0.0, "max": 4.0, "step": 0.05},
	{"name": "detail_frequency", "min": 0.005, "max": 0.2, "step": 0.005},
]

const TERRAIN_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform vec3 low_colour;
uniform vec3 high_colour;
uniform float low_height;
uniform float high_height;
varying float world_height;
varying vec3 world_normal;
void vertex() {
	world_height = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	// NORMAL is view-space by the time it reaches fragment(), so comparing it
	// to world up there measures the camera, not the ground -- the slope
	// shading swam around as you orbited. Carry the world normal across.
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	float t = clamp((world_height - low_height) / max(high_height - low_height, 0.001), 0.0, 1.0);
	vec3 base = mix(low_colour, high_colour, t);
	// Flat ground reads as settled dust; steep faces as scoured rock.
	float slope = 1.0 - clamp(dot(world_normal, vec3(0.0, 1.0, 0.0)), 0.0, 1.0);
	ALBEDO = mix(base, base * 0.5, slope);
	ROUGHNESS = 0.95;
}
"""

var _view: OrbitView
var _mesh_instance: MeshInstance3D
var _material: ShaderMaterial

var _seed_edit: LineEdit
var _size_spin: SpinBox
var _res_spin: SpinBox
var _auto: CheckBox
var _stats: RichTextLabel
var _status: Label
var _anchor_box: VBoxContainer

var _values: Dictionary = {}
var _anchors: Array = [{"x": 0.0, "z": 0.0, "radius": 10.0, "falloff": 14.0}]
var _last_data: TerrainMeshData = null
var _framed_size: float = -1.0


func _init() -> void:
	split_offset = 330


func _ready() -> void:
	var defaults := TerrainGenerator.new(0)
	for p in PARAMS:
		_values[p.name] = defaults.get(p.name)

	_build_controls()
	_build_view()
	_regenerate()


func _build_controls() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 320
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	col.add_child(ToolTheme.heading("seed"))
	var seed_row := HBoxContainer.new()
	_seed_edit = LineEdit.new()
	_seed_edit.text = "12345"
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.tooltip_text = "The terrain seed. In game this is SeedUtils.derive(world_seed, player_number)."
	_seed_edit.text_submitted.connect(func(_t: String) -> void: _regenerate())
	seed_row.add_child(_seed_edit)
	var roll := Button.new()
	roll.text = "Random"
	roll.pressed.connect(func() -> void:
		_seed_edit.text = str(randi())
		_regenerate()
	)
	seed_row.add_child(roll)
	col.add_child(seed_row)

	col.add_child(ToolTheme.heading("extent"))
	_size_spin = _labelled_spin(col, "size", 160.0, 40.0, 600.0, 10.0,
			"DustRegion.region_size in the game scene")
	_res_spin = _labelled_spin(col, "resolution", 80.0, 8.0, 240.0, 1.0,
			"DustRegion.region_resolution. Higher = finer mesh, slower generation.")

	col.add_child(ToolTheme.heading("shape"))
	col.add_child(ToolTheme.dim_label(
			"Defaults come from terrain_generator.gd. Each noise layer is seeded separately "
			+ "(SeedUtils.derive_from_name), so changing one layer never shifts another."))
	for p in PARAMS:
		_param_slider(col, p)

	col.add_child(ToolTheme.heading("anchors"))
	col.add_child(ToolTheme.dim_label(
			"Flattened ground for a hub. The wells cannot move, so the dust is smoothed to meet them."))
	_anchor_box = VBoxContainer.new()
	col.add_child(_anchor_box)
	var add_anchor := Button.new()
	add_anchor.text = "+ anchor"
	add_anchor.pressed.connect(func() -> void:
		_anchors.append({"x": 0.0, "z": 0.0, "radius": 10.0, "falloff": 14.0})
		_draw_anchors()
		_regenerate()
	)
	col.add_child(add_anchor)
	_draw_anchors()

	col.add_child(ToolTheme.heading("generate"))
	_auto = CheckBox.new()
	_auto.text = "Regenerate while dragging"
	_auto.button_pressed = true
	col.add_child(_auto)

	var gen := Button.new()
	gen.text = "Generate"
	gen.pressed.connect(_regenerate)
	col.add_child(gen)

	var reset := Button.new()
	reset.text = "Reset to game defaults"
	reset.pressed.connect(func() -> void:
		var d := TerrainGenerator.new(0)
		for p in PARAMS:
			_values[p.name] = d.get(p.name)
		_rebuild_sliders()
		_regenerate()
	)
	col.add_child(reset)

	col.add_child(ToolTheme.heading("write back"))
	col.add_child(ToolTheme.dim_label(
			"The generator's parameters are plain vars, not exports on a Resource, so there is no "
			+ "file to save. This rewrites the default values in terrain_generator.gd itself."))
	var apply := Button.new()
	apply.text = "Apply defaults to game"
	apply.pressed.connect(_confirm_apply)
	col.add_child(apply)

	_status = ToolTheme.dim_label("")
	col.add_child(_status)


func _labelled_spin(parent: Control, label: String, value: float, lo: float, hi: float,
		step: float, tip: String) -> SpinBox:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 110
	l.tooltip_text = tip
	row.add_child(l)
	var spin := SpinBox.new()
	spin.min_value = lo
	spin.max_value = hi
	spin.step = step
	spin.value = value
	spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spin.value_changed.connect(func(_v: float) -> void: _regenerate())
	row.add_child(spin)
	parent.add_child(row)
	return spin


func _param_slider(parent: Control, p: Dictionary) -> void:
	var row := VBoxContainer.new()
	row.name = "param_%s" % p.name
	var head := HBoxContainer.new()
	var l := Label.new()
	l.text = String(p.name).replace("_", " ")
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(l)
	var readout := Label.new()
	readout.text = "%.4f" % _values[p.name]
	readout.add_theme_color_override("font_color", ToolTheme.ACCENT)
	head.add_child(readout)
	row.add_child(head)

	var slider := HSlider.new()
	slider.min_value = p.min
	slider.max_value = p.max
	slider.step = p.step
	slider.value = _values[p.name]
	slider.value_changed.connect(func(v: float) -> void:
		_values[p.name] = v
		readout.text = "%.4f" % v
		if _auto.button_pressed:
			_regenerate()
	)
	slider.drag_ended.connect(func(changed: bool) -> void:
		if changed and not _auto.button_pressed:
			_regenerate()
	)
	row.add_child(slider)
	parent.add_child(row)


func _rebuild_sliders() -> void:
	for p in PARAMS:
		var row: Node = find_child("param_%s" % p.name, true, false)
		if row == null:
			continue
		var readout: Label = row.get_child(0).get_child(1)
		var slider: HSlider = row.get_child(1)
		slider.set_value_no_signal(_values[p.name])
		readout.text = "%.4f" % _values[p.name]


func _draw_anchors() -> void:
	for c in _anchor_box.get_children():
		c.queue_free()
	for i in _anchors.size():
		var a: Dictionary = _anchors[i]
		var frame := PanelContainer.new()
		var box := VBoxContainer.new()
		frame.add_child(box)
		var head := HBoxContainer.new()
		var l := Label.new()
		l.text = "anchor %d" % (i + 1)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(l)
		var del := Button.new()
		del.text = "×"
		var index := i
		del.pressed.connect(func() -> void:
			_anchors.remove_at(index)
			_draw_anchors()
			_regenerate()
		)
		head.add_child(del)
		box.add_child(head)
		for key in ["x", "z", "radius", "falloff"]:
			var row := HBoxContainer.new()
			var kl := Label.new()
			kl.text = key
			kl.custom_minimum_size.x = 60
			row.add_child(kl)
			var spin := SpinBox.new()
			spin.min_value = -400.0
			spin.max_value = 400.0
			spin.step = 0.5
			spin.value = a[key]
			spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var k: String = key
			spin.value_changed.connect(func(v: float) -> void:
				a[k] = v
				_regenerate()
			)
			row.add_child(spin)
			box.add_child(row)
		_anchor_box.add_child(frame)


func _build_view() -> void:
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)

	_view = OrbitView.new()
	right.add_child(_view)

	_mesh_instance = MeshInstance3D.new()
	_material = ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = TERRAIN_SHADER
	_material.shader = shader
	_material.set_shader_parameter("low_colour", Vector3(
			ToolTheme.TERRAIN_LOW.r, ToolTheme.TERRAIN_LOW.g, ToolTheme.TERRAIN_LOW.b))
	_material.set_shader_parameter("high_colour", Vector3(
			ToolTheme.TERRAIN_HIGH.r, ToolTheme.TERRAIN_HIGH.g, ToolTheme.TERRAIN_HIGH.b))
	_mesh_instance.material_override = _material
	_view.mount(_mesh_instance)

	var bar := HBoxContainer.new()
	var wire := CheckBox.new()
	wire.text = "Wireframe"
	wire.toggled.connect(func(on: bool) -> void:
		_view.viewport.debug_draw = (
			Viewport.DEBUG_DRAW_WIREFRAME if on else Viewport.DEBUG_DRAW_DISABLED
		)
	)
	bar.add_child(wire)
	_stats = RichTextLabel.new()
	_stats.bbcode_enabled = true
	_stats.fit_content = true
	_stats.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_stats)
	right.add_child(bar)


func _regenerate() -> void:
	var gen := TerrainGenerator.new(
			int(_seed_edit.text) if _seed_edit.text.is_valid_int() else 0,
			_size_spin.value,
			int(_res_spin.value))
	for p in PARAMS:
		gen.set(p.name, _values[p.name])
	for a in _anchors:
		gen.add_anchor(Vector3(a.x, 0.0, a.z), a.radius, a.falloff)

	var data: TerrainMeshData = gen.generate()
	_last_data = data
	_mesh_instance.mesh = data.build_mesh()

	var lo := INF
	var hi := -INF
	for h in data.heights:
		lo = minf(lo, h)
		hi = maxf(hi, h)
	_material.set_shader_parameter("low_height", lo)
	_material.set_shader_parameter("high_height", hi)

	# Frame on the first build and whenever the extent changes; leave the camera
	# alone the rest of the time so dragging a slider does not yank the view
	# back while you are studying a ridge.
	if not is_equal_approx(_framed_size, data.size):
		_framed_size = data.size
		_view.frame(data.size * 0.5)

	# vertices is a PackedVector3Array: size() is already the vertex count, not
	# a float count. Dividing by 3 under-reported it by exactly 3x.
	_stats.text = ("  [color=#8a8378]fingerprint[/color] [color=#e0b155]%s[/color]"
			+ "   [color=#8a8378]verts[/color] %s   [color=#8a8378]height[/color] %.1f..%.1f"
			+ "   [color=#8a8378]built in[/color] %d ms") % [
		data.fingerprint(), data.vertices.size(), lo, hi, data.generation_ms,
	]


func _confirm_apply() -> void:
	var changes: Array[String] = []
	var defaults := TerrainGenerator.new(0)
	for p in PARAMS:
		var was: float = defaults.get(p.name)
		var now: float = _values[p.name]
		if not is_equal_approx(was, now):
			changes.append("%s:  %s  ->  %s" % [p.name, TresWriter._float(was), TresWriter._float(now)])
	if changes.is_empty():
		_say("nothing to apply -- values already match the game", ToolTheme.TEXT_DIM)
		return

	var dialog := ConfirmationDialog.new()
	dialog.title = "Rewrite terrain_generator.gd?"
	dialog.dialog_text = ("This edits the game's source file:\n  %s\n\n%s\n\n"
			+ "Every seed in the game changes shape. Existing worlds will regenerate "
			+ "their terrain differently.") % [GENERATOR_PATH, "\n".join(changes)]
	dialog.ok_button_text = "Rewrite"
	dialog.confirmed.connect(_apply_to_game)
	add_child(dialog)
	dialog.popup_centered(Vector2i(520, 260))


## Patch the `var x: float = N` defaults in place.
##
## This is the one place the tool writes GDScript instead of data, so it is
## deliberately narrow: it only rewrites the numeric literal on a line that
## already declares exactly the parameter it expects, it refuses to write if any
## parameter is missing, and it re-parses the file afterwards to confirm the
## generator still loads and reports the values we asked for. A half-applied
## edit here would corrupt the game's worldgen.
func _apply_to_game() -> void:
	var text: String = FileAccess.get_file_as_string(GENERATOR_PATH)
	if text.is_empty():
		_say("could not read %s" % GENERATOR_PATH, ToolTheme.ERR)
		return

	var updated: String = text
	for p in PARAMS:
		var re := RegEx.create_from_string(
				"(?m)^(var\\s+%s\\s*:\\s*float\\s*=\\s*)([-0-9.eE+]+)\\s*$" % p.name)
		var m: RegExMatch = re.search(updated)
		if m == null:
			_say("aborted: no `var %s: float = ...` line in %s -- nothing was written"
					% [p.name, GENERATOR_PATH.get_file()], ToolTheme.ERR)
			return
		updated = (updated.substr(0, m.get_start(2))
				+ TresWriter._float(_values[p.name])
				+ updated.substr(m.get_end(2)))

	var f := FileAccess.open(GENERATOR_PATH, FileAccess.WRITE)
	if f == null:
		_say("could not write: %s" % error_string(FileAccess.get_open_error()), ToolTheme.ERR)
		return
	f.store_string(updated)
	f.close()

	# Confirm the file we just wrote still compiles and holds what we intended.
	var reloaded: Script = load(GENERATOR_PATH)
	if reloaded == null:
		_say("WROTE A FILE THAT WILL NOT COMPILE -- restore %s from git now"
				% GENERATOR_PATH, ToolTheme.ERR)
		return
	var check: Object = reloaded.new(0)
	for p in PARAMS:
		if not is_equal_approx(check.get(p.name), _values[p.name]):
			_say("wrote %s but it reads back as %s -- check the file"
					% [p.name, check.get(p.name)], ToolTheme.ERR)
			return
	_say("applied to %s and verified" % GENERATOR_PATH.get_file(), ToolTheme.OK)


func _say(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)
