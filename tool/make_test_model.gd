extends Node
## Builds an animated .glb so the model viewer can be tested without hunting for
## an asset. The game ships no 3D models yet, which meant the Models panel was
## written but never actually run against a file.
##
##   godot --headless --path <tool> res://tool/make_test_model.tscn -- <out.glb>
##
## Not part of the tool. Delete it once there are real models to open.

const ANIMS := {
	"idle": {"length": 2.0, "bob": 0.12, "spin": 0.0},
	"walk": {"length": 1.0, "bob": 0.35, "spin": 0.0},
	"turn_in_place": {"length": 3.0, "bob": 0.0, "spin": TAU},
}


func _ready() -> void:
	var out: String = "test_model.glb"
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]

	var root := Node3D.new()
	root.name = "TestFigure"

	# Roughly human-proportioned so the viewer's 1.8 m reference has something
	# sensible to sit next to.
	var body := MeshInstance3D.new()
	body.name = "Body"
	var box := BoxMesh.new()
	box.size = Vector3(0.5, 1.7, 0.3)
	body.mesh = box
	body.position = Vector3(0, 0.85, 0)
	root.add_child(body)
	body.owner = root

	var head := MeshInstance3D.new()
	head.name = "Head"
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	head.mesh = sphere
	head.position = Vector3(0, 1.86, 0)
	root.add_child(head)
	head.owner = root

	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	root.add_child(player)
	player.owner = root

	var library := AnimationLibrary.new()
	for name in ANIMS:
		library.add_animation(name, _make_animation(ANIMS[name]))
	player.add_animation_library("", library)

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err: Error = doc.append_from_scene(root, state)
	if err != OK:
		printerr("append_from_scene failed: %s" % error_string(err))
		get_tree().quit(1)
		return
	err = doc.write_to_filesystem(state, out)
	print("wrote %s -> %s (%d animations)" % [out, error_string(err), ANIMS.size()])
	get_tree().quit(0 if err == OK else 1)


func _make_animation(spec: Dictionary) -> Animation:
	var anim := Animation.new()
	anim.length = spec.length

	var pos := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(pos, NodePath("Body"))
	for i in 5:
		var t: float = spec.length * i / 4.0
		var lift: float = sin(float(i) / 4.0 * TAU) * spec.bob
		anim.position_track_insert_key(pos, t, Vector3(0, 0.85 + lift, 0))

	var rot := anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(rot, NodePath("Body"))
	for i in 5:
		var t: float = spec.length * i / 4.0
		var angle: float = spec.spin * i / 4.0
		anim.rotation_track_insert_key(rot, t, Quaternion(Vector3.UP, angle))

	var head_pos := anim.add_track(Animation.TYPE_POSITION_3D)
	anim.track_set_path(head_pos, NodePath("Head"))
	for i in 5:
		var t: float = spec.length * i / 4.0
		var lift: float = sin(float(i) / 4.0 * TAU) * spec.bob
		anim.position_track_insert_key(head_pos, t, Vector3(0, 1.86 + lift, 0))
	return anim
