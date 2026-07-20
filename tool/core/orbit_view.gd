class_name OrbitView
extends SubViewportContainer
## A 3D viewport you can orbit with the mouse. Shared by the worldgen studio,
## the character panel and the model viewer -- they all need "look at this thing
## from any angle" and there is no reason for three implementations of it.
##
## Drag to orbit, wheel to zoom, middle-drag to pan the focus point.

const _MIN_PITCH := -1.4
const _MAX_PITCH := 1.4

var yaw: float = 0.6
var pitch: float = -0.5
var distance: float = 90.0
var focus: Vector3 = Vector3.ZERO
var pan_speed: float = 0.12

var viewport: SubViewport
var camera: Camera3D
var world_root: Node3D

var _dragging := false
var _panning := false


func _init() -> void:
	stretch = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	viewport = SubViewport.new()
	viewport.handle_input_locally = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	world_root = Node3D.new()
	world_root.name = "World"
	viewport.add_child(world_root)

	camera = Camera3D.new()
	# 45 rather than the default 75: at the distance a 2 m figure gets framed
	# from, a wide lens stretches whatever is nearest the camera badly enough
	# that the height reference -- the one thing here that exists to be compared
	# against -- read as twice the size of the model beside it.
	camera.fov = 45.0
	viewport.add_child(camera)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	# The Great Dimming: a hazy amber sky, never blue.
	env.background_color = Color("2a2620")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8a7c63")
	# Brighter than the game's own dusk on purpose. This is an inspection light,
	# not a mood light -- a terrain you cannot read the slopes of is useless to
	# tune against, and the game's twilight is dark enough to hide them.
	env.ambient_light_energy = 1.0
	env.fog_enabled = true
	env.fog_light_color = Color("3a342b")
	env.fog_density = 0.0006
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	viewport.add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.light_color = Color("f0dcb4")
	sun.light_energy = 1.5
	sun.rotation_degrees = Vector3(-42, 38, 0)
	viewport.add_child(sun)

	_update_camera()


## Drop the thing being previewed in here. Returns the node so callers can keep
## a handle on it.
func mount(node: Node3D) -> Node3D:
	world_root.add_child(node)
	return node


func clear_world() -> void:
	for c in world_root.get_children():
		c.queue_free()


## Frame an object of roughly this radius, centred on `at`.
func frame(radius: float, at: Vector3 = Vector3.ZERO) -> void:
	focus = at
	distance = maxf(radius * 2.2, 1.0)
	_update_camera()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_dragging = event.pressed
			MOUSE_BUTTON_MIDDLE:
				_panning = event.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					distance = maxf(distance * 0.88, 0.5)
					_update_camera()
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					distance = minf(distance * 1.14, 2000.0)
					_update_camera()
	elif event is InputEventMouseMotion:
		if _dragging:
			yaw -= event.relative.x * 0.008
			pitch = clampf(pitch - event.relative.y * 0.008, _MIN_PITCH, _MAX_PITCH)
			_update_camera()
		elif _panning:
			# Pan along the camera's own axes, scaled by distance so the drag
			# feels the same whether you are zoomed in or way out.
			var scale: float = distance * 0.002
			var right: Vector3 = camera.global_transform.basis.x
			var up: Vector3 = camera.global_transform.basis.y
			focus -= (right * event.relative.x - up * event.relative.y) * scale
			_update_camera()


func _update_camera() -> void:
	if camera == null:
		return
	# Tie the depth range to how far the camera currently is, not to the
	# subject's size -- zooming changes the former and not the latter, and it is
	# the ratio that decides depth precision. A fixed 0.05..4000 span is
	# 80000:1, which GL compatibility cannot hold: a flat ground plane seen at a
	# grazing angle broke into z-fighting stripes. Keeping it near 500:1 at any
	# zoom level costs nothing and the stripes go.
	camera.near = maxf(distance * 0.02, 0.02)
	camera.far = maxf(distance * 10.0, 50.0)

	var offset := Vector3(
		cos(pitch) * sin(yaw),
		sin(-pitch),
		cos(pitch) * cos(yaw),
	) * distance
	camera.global_position = focus + offset
	camera.look_at(focus, Vector3.UP)
