class_name ModelPanel
extends HSplitContainer
## Drop in a 3D model, look at it, play its animations.
##
## Models are loaded at RUNTIME through GLTFDocument rather than imported into
## this project, and that is a deliberate choice with a real payoff:
##
##   * The game's assets/ folder is not junctioned, and it should not be. Godot
##     writes a .import sidecar next to every asset it imports, keyed to the
##     importing project. Two projects sharing one assets/ folder would fight
##     over those files forever.
##   * Runtime loading means you can inspect a .glb that lives anywhere on disk
##     -- a download, an export straight out of Blender -- before deciding it
##     belongs in the game at all. Which is the actual workflow.
##
## The cost is that this reads glTF (.glb/.gltf) only. That is the format Godot
## can parse without an import step; .blend/.fbx cannot be loaded this way.

const REFERENCE_HEIGHT := 1.8

var _view: OrbitView
var _model_root: Node3D
var _player: AnimationPlayer
var _anim_list: ItemList
var _stats: RichTextLabel
var _status: Label
var _path_edit: LineEdit
var _speed: HSlider
var _reference: Node3D
var _current_path: String = ""


func _init() -> void:
	split_offset = 320


func _ready() -> void:
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 310
	add_child(col)

	col.add_child(ToolTheme.heading("model"))
	col.add_child(ToolTheme.dim_label("glTF only (.glb / .gltf). Loaded straight off disk — nothing is imported and the game's assets folder is untouched."))

	_path_edit = LineEdit.new()
	_path_edit.placeholder_text = "path to a .glb"
	_path_edit.text_submitted.connect(func(t: String) -> void: load_model(t))
	col.add_child(_path_edit)

	var browse := Button.new()
	browse.text = "Browse…"
	browse.pressed.connect(_browse)
	col.add_child(browse)

	var install := Button.new()
	install.text = "Copy into game assets/models"
	install.tooltip_text = ("Copies the file into ../mylittlerpg/assets/models/. "
			+ "Godot will import it the next time the game project is opened.")
	install.pressed.connect(_install)
	col.add_child(install)

	col.add_child(ToolTheme.heading("animations"))
	_anim_list = ItemList.new()
	_anim_list.custom_minimum_size.y = 160
	_anim_list.item_selected.connect(_on_anim_selected)
	col.add_child(_anim_list)

	var controls := HBoxContainer.new()
	var play := Button.new()
	play.text = "Play"
	play.pressed.connect(func() -> void:
		if _player != null and _anim_list.is_anything_selected():
			_on_anim_selected(_anim_list.get_selected_items()[0])
	)
	controls.add_child(play)
	var stop := Button.new()
	stop.text = "Stop"
	stop.pressed.connect(func() -> void:
		if _player != null:
			_player.stop()
	)
	controls.add_child(stop)
	col.add_child(controls)

	var speed_row := HBoxContainer.new()
	var sl := Label.new()
	sl.text = "speed"
	sl.custom_minimum_size.x = 60
	speed_row.add_child(sl)
	_speed = HSlider.new()
	_speed.min_value = 0.0
	_speed.max_value = 2.0
	_speed.step = 0.05
	_speed.value = 1.0
	_speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_speed.value_changed.connect(func(v: float) -> void:
		if _player != null:
			_player.speed_scale = v
	)
	speed_row.add_child(_speed)
	col.add_child(speed_row)

	col.add_child(ToolTheme.heading("view"))
	var ref_cb := CheckBox.new()
	ref_cb.text = "1.8 m reference"
	ref_cb.button_pressed = true
	ref_cb.tooltip_text = "A human-height box. Scale is the thing that is wrong most often and the hardest to eyeball."
	ref_cb.toggled.connect(func(on: bool) -> void:
		if _reference != null:
			_reference.visible = on
	)
	col.add_child(ref_cb)

	var wire := CheckBox.new()
	wire.text = "Wireframe"
	wire.toggled.connect(func(on: bool) -> void:
		_view.viewport.debug_draw = (
			Viewport.DEBUG_DRAW_WIREFRAME if on else Viewport.DEBUG_DRAW_DISABLED
		)
	)
	col.add_child(wire)

	_status = ToolTheme.dim_label("no model loaded")
	col.add_child(_status)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)
	_view = OrbitView.new()
	right.add_child(_view)
	_stats = RichTextLabel.new()
	_stats.bbcode_enabled = true
	_stats.fit_content = true
	_stats.custom_minimum_size.y = 60
	right.add_child(_stats)

	_build_stage()
	_view.frame(2.5)


## A one-metre line grid and a human-height reference, so a model is judged
## against something rather than floating in the void.
##
## This was a solid PlaneMesh first, and under GL compatibility it striped
## itself with light horizontal bands at grazing angles. Not fog, not the depth
## prepass, not the near/far ratio, and not two meshes fighting -- the scene was
## verified to hold exactly one plane. Subdividing it made the banding denser,
## which points at the renderer's handling of a large flat surface rather than
## anything this code was doing. Rather than keep guessing at a decorative
## floor, it is drawn as lines: a grid is what a model viewer wants anyway,
## since it gives an actual one-metre scale rather than a brown expanse, and
## lines have no surface to band.
func _build_stage() -> void:
	const HALF := 5
	var mesh := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for i in range(-HALF, HALF + 1):
		# The axes through the origin read brighter: that is where a model is
		# expected to stand, and it is the line you check a pivot against.
		var axis: bool = i == 0
		var colour: Color = ToolTheme.ACCENT if axis else ToolTheme.LINE
		colour.a = 1.0 if axis else 0.55
		mesh.surface_set_color(colour)
		mesh.surface_add_vertex(Vector3(i, 0, -HALF))
		mesh.surface_set_color(colour)
		mesh.surface_add_vertex(Vector3(i, 0, HALF))
		mesh.surface_set_color(colour)
		mesh.surface_add_vertex(Vector3(-HALF, 0, i))
		mesh.surface_set_color(colour)
		mesh.surface_add_vertex(Vector3(HALF, 0, i))
	mesh.surface_end()

	var grid := MeshInstance3D.new()
	grid.mesh = mesh
	_view.mount(grid)

	_reference = Node3D.new()
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.45, REFERENCE_HEIGHT, 0.25)
	body.mesh = box
	body.position = Vector3(1.2, REFERENCE_HEIGHT * 0.5, 0.0)
	var ref_mat := StandardMaterial3D.new()
	ref_mat.albedo_color = Color(0.88, 0.69, 0.33, 0.32)
	ref_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	body.material_override = ref_mat
	_reference.add_child(body)
	_view.mount(_reference)

	_model_root = Node3D.new()
	_view.mount(_model_root)


func _browse() -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.glb,*.gltf ; glTF model"])
	dialog.use_native_dialog = true
	dialog.file_selected.connect(func(p: String) -> void: load_model(p))
	add_child(dialog)
	dialog.popup_centered(Vector2i(900, 600))


func load_model(path: String) -> void:
	path = path.strip_edges()
	if path.is_empty():
		return
	if not FileAccess.file_exists(path):
		_say("no such file: %s" % path, ToolTheme.ERR)
		return
	var ext: String = path.get_extension().to_lower()
	if ext != "glb" and ext != "gltf":
		_say("%s is not glTF. Export from Blender as .glb — .fbx and .blend cannot be read without an import step."
				% path.get_file(), ToolTheme.ERR)
		return

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_file(path, state)
	if err != OK:
		_say("could not parse: %s" % error_string(err), ToolTheme.ERR)
		return
	var scene: Node = doc.generate_scene(state)
	if scene == null:
		_say("parsed, but produced no scene", ToolTheme.ERR)
		return

	for c in _model_root.get_children():
		c.queue_free()
	_model_root.add_child(scene)
	_current_path = path
	_path_edit.text = path
	_player = _find_animation_player(scene)
	_populate_animations()
	_report(scene, path)


func _find_animation_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var found: AnimationPlayer = _find_animation_player(c)
		if found != null:
			return found
	return null


func _populate_animations() -> void:
	_anim_list.clear()
	if _player == null:
		_anim_list.add_item("(no AnimationPlayer in this file)")
		_anim_list.set_item_disabled(0, true)
		return
	var names: PackedStringArray = _player.get_animation_list()
	if names.is_empty():
		_anim_list.add_item("(no animations)")
		_anim_list.set_item_disabled(0, true)
		return
	for n in names:
		var anim: Animation = _player.get_animation(n)
		_anim_list.add_item("%s   %.2fs" % [n, anim.length if anim else 0.0])
	_anim_list.select(0)
	_on_anim_selected(0)


func _on_anim_selected(index: int) -> void:
	if _player == null:
		return
	var names: PackedStringArray = _player.get_animation_list()
	if index < 0 or index >= names.size():
		return
	var anim: Animation = _player.get_animation(names[index])
	if anim != null:
		# Everything here is a loop worth watching; the file's own loop mode is
		# usually left at whatever the exporter defaulted to.
		anim.loop_mode = Animation.LOOP_LINEAR
	_player.speed_scale = _speed.value
	_player.play(names[index])


func _report(scene: Node, path: String) -> void:
	var aabb := AABB()
	var meshes: int = 0
	var verts: int = 0
	var first := true
	for m in _all_mesh_instances(scene):
		meshes += 1
		var mesh: Mesh = m.mesh
		if mesh == null:
			continue
		for s in mesh.get_surface_count():
			verts += mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX].size()
		var box: AABB = m.global_transform * mesh.get_aabb()
		aabb = box if first else aabb.merge(box)
		first = false

	# Frame the model AND the reference standing next to it -- the comparison is
	# the point, so cropping the thing being compared against defeats it.
	var subject := aabb.merge(AABB(Vector3(1.0, 0.0, -0.2), Vector3(0.7, REFERENCE_HEIGHT, 0.4)))
	_view.frame(maxf(subject.size.length() * 0.6, 1.2), subject.get_center())
	var size := aabb.size
	_stats.text = ("  [color=#8a8378]meshes[/color] %d   [color=#8a8378]verts[/color] %d"
			+ "   [color=#8a8378]size[/color] %.2f × %.2f × %.2f m"
			+ "   [color=#8a8378]animations[/color] %d") % [
		meshes, verts, size.x, size.y, size.z,
		_player.get_animation_list().size() if _player != null else 0,
	]
	var note := ""
	if size.y > 0.0 and (size.y > REFERENCE_HEIGHT * 4.0 or size.y < REFERENCE_HEIGHT * 0.05):
		# Wrong-scale exports are the single most common glTF problem.
		note = "  —  height %.2f m looks off against a 1.8 m human; check export scale" % size.y
	_say("loaded %s%s" % [path.get_file(), note],
			ToolTheme.WARN if not note.is_empty() else ToolTheme.OK)


func _all_mesh_instances(node: Node, out: Array[MeshInstance3D] = []) -> Array[MeshInstance3D]:
	if node is MeshInstance3D:
		out.append(node)
	for c in node.get_children():
		_all_mesh_instances(c, out)
	return out


func _install() -> void:
	if _current_path.is_empty():
		_say("load a model first", ToolTheme.WARN)
		return
	var target_dir := "res://assets/models"
	# assets/ is NOT junctioned, so res://assets does not resolve to the game.
	# Go through the real filesystem path instead.
	var game_dir: String = ProjectSettings.globalize_path("res://").path_join("../mylittlerpg/assets/models")
	game_dir = game_dir.simplify_path()
	if not DirAccess.dir_exists_absolute(game_dir):
		_say("no such folder: %s" % game_dir, ToolTheme.ERR)
		return
	var target: String = game_dir.path_join(_current_path.get_file())
	if FileAccess.file_exists(target):
		_say("%s already exists in assets/models — rename it first" % _current_path.get_file(),
				ToolTheme.WARN)
		return
	var err: Error = DirAccess.copy_absolute(_current_path, target)
	if err != OK:
		_say("copy failed: %s" % error_string(err), ToolTheme.ERR)
		return
	_say("copied to assets/models/%s — open the game project to import it" % _current_path.get_file(),
			ToolTheme.OK)


func _say(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)
