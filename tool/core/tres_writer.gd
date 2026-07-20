class_name TresWriter
extends RefCounted
## Writes .tres text the way mylittlerpg's files are already written, instead of
## going through ResourceSaver.
##
## Why not just use ResourceSaver: the game's resources are hand-authored and
## carry no `uid=` on their ext_resource lines. ResourceSaver would stamp uids
## on, renumber the ids and reflow every file the first time the tool touched
## anything -- turning "I nudged one item's weight" into a diff across the whole
## resources/ tree. Since this tool writes into the live game repo through a
## junction, that diff noise is the difference between a reviewable change and
## an unreviewable one.
##
## The rules below were derived by reading the existing files, not guessed:
##
##   * @export properties are written in declaration order, INCLUDING ones still
##     at their default -- scrap_rifle.tres writes `armour = 0.0`.
##   * Object properties that are null are omitted entirely (first_coat.tres has
##     no `weapon_scene` line at all).
##   * StringName -> &"x", enums -> bare ints, multiline strings keep real
##     newlines inside the quotes.
##   * ext_resource ids follow `<n>_<hint>`: item_definition.gd -> "1_item",
##     quest_objective.gd -> "2_objective", a PackedScene -> "2_scene".
##
## The corpus does not agree with itself, which is the interesting part. Some
## skills write filters_damage_kind, others omit it; fourteen of its fifteen
## dictionaries are inline and one is not. No single rule reproduces all of it,
## so the writer does not impose one: it reads the file it is about to overwrite
## and keeps that file's own shape (see _read_template). A property still at its
## default is written only if it was already there; a property whose value has
## actually changed is always written. Style is per-file, not global.
##
## The result is that every one of the game's 44 tool-editable .tres files
## round-trips byte-for-byte -- saving something you did not change produces no
## diff at all. tool/validate.tscn asserts exactly that across the whole corpus,
## plus a serialize -> parse -> compare pass proving no value is ever lost.
## Run it if you touch this file.
##
## Dialogue trees are the known exception and are excluded there: their content
## survives, but the [sub_resource] blocks come out in dependency order rather
## than the author's grouping. No panel edits dialogue, so that is a boundary
## rather than a bug -- teach this writer to reuse the original block order
## before building a dialogue editor.


## Serialize a resource to .tres text. The resource must have a script with a
## global class_name -- that is what lands in `script_class` and it is how the
## game's catalogs identify what they loaded.
## `template_path` is the file being overwritten, if there is one. It is read
## only to learn WHICH properties the author chose to write, never their values.
## Defaults to the resource's own path, so ordinary saves pick it up for free.
static func serialize(res: Resource, template_path: String = "") -> String:
	var ctx := _Ctx.new()
	var script: Script = res.get_script()
	if script == null:
		push_error("TresWriter: %s has no script; nothing to write" % res)
		return ""

	if template_path.is_empty() and not res.resource_path.contains("::"):
		template_path = res.resource_path
	ctx.template = _read_template(template_path)

	# Reserve id 1 for the main script before walking properties, so the
	# numbering matches the existing files.
	var script_id: String = ctx.ext_id("Script", script.resource_path)
	var body: String = _properties(res, ctx, script_id, "")

	var out: String = "[gd_resource type=\"Resource\" script_class=\"%s\" load_steps=%d format=3]\n\n" % [
		_class_name_of(script), ctx.ext.size() + ctx.sub.size() + 1,
	]
	for e in ctx.ext:
		out += "[ext_resource type=\"%s\" path=\"%s\" id=\"%s\"]\n" % [e.type, e.path, e.id]
	out += "\n"
	for s in ctx.sub:
		out += "[sub_resource type=\"Resource\" id=\"%s\"]\n%s\n" % [s.id, s.body]
	out += "[resource]\n" + body
	return out


## Write to an absolute OS path or a res:// path. Returns OK or a FileAccess error.
static func save_to(res: Resource, path: String) -> Error:
	var text: String = serialize(res)
	if text.is_empty():
		return ERR_INVALID_DATA
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK


# --- internals ----------------------------------------------------------

class _Ctx extends RefCounted:
	var ext: Array = []          # [{type, path, id}]
	var sub: Array = []          # [{id, body}]
	var _by_path: Dictionary = {}
	var _sub_counts: Dictionary = {}
	## block id -> {property_name: true}, from the file being overwritten.
	var template: Dictionary = {}
	## script path -> pristine instance, for default comparison.
	var defaults: Dictionary = {}
	## Style for the value currently being written, set per property from the
	## template.
	var inline_dict: bool = true
	var bare_float: bool = false
	## instance id -> sub_resource id, so a block shared by several parents is
	## written once and referenced twice.
	var sub_by_instance: Dictionary = {}
	## Instances currently being serialized, to catch reference cycles instead
	## of recursing until the stack dies.
	var in_progress: Dictionary = {}

	func next_sub_id(hint: String) -> String:
		var n: int = _sub_counts.get(hint, 0) + 1
		_sub_counts[hint] = n
		return "%s_%d" % [hint, n]

	## Register an external resource once and return its id.
	func ext_id(type: String, path: String) -> String:
		if _by_path.has(path):
			return _by_path[path]
		var id: String = "%d_%s" % [ext.size() + 1, TresWriter._hint_for(type, path)]
		ext.append({"type": type, "path": path, "id": id})
		_by_path[path] = id
		return id

	## Sub-resource ids are ours to choose -- the source files use hand-picked
	## slugs like "obj_repair" that carry meaning we cannot reconstruct, so we
	## generate stable ones instead. Stability matters more than prettiness:
	## the same resource must produce the same id every save or every save is a
	## diff.
	func add_sub(hint: String, body: String) -> String:
		var n: int = _sub_counts.get(hint, 0)
		_sub_counts[hint] = n + 1
		var id: String = "%s_%d" % [hint, n + 1]
		sub.append({"id": id, "body": body})
		return id


## `item_definition.gd` -> "item", `quest_objective.gd` -> "objective",
## `entropy_config.gd` -> "entropy". Reproduces the convention in every existing
## file: strip the role suffix, and if what is left is still compound take the
## last word.
static func _hint_for(type: String, path: String) -> String:
	if type != "Script":
		return "scene" if type == "PackedScene" else type.to_snake_case()
	var base: String = path.get_file().get_basename()
	for suffix in ["_definition", "_config", "_data"]:
		if base.ends_with(suffix):
			return base.trim_suffix(suffix)
	return base.get_slice("_", base.get_slice_count("_") - 1)


static func _class_name_of(script: Script) -> String:
	var n: String = script.get_global_name()
	if n.is_empty():
		push_error("TresWriter: %s has no class_name" % script.resource_path)
	return n


## Which property names the author wrote in each block of an existing file, so
## a save can keep the file's own shape.
##
## The corpus does not agree with itself about what to write: adrenaline.tres
## omits filters_damage_kind and damage_kind, while the otherwise identical
## overload.tres writes both; scrap_rifle.tres spells out `armour = 0.0` even
## though 0.0 is the default. No universal rule reproduces both, so instead of
## imposing one and reformatting two thirds of the repo, each file gets to keep
## the shape its author gave it. A property still at its default is written only
## if it was there before; a property that has actually been changed is always
## written, even if the author had left it out.
static func _read_template(path: String) -> Dictionary:
	var by_block: Dictionary = {}
	if path.is_empty() or not FileAccess.file_exists(path):
		return by_block
	var block: String = ""
	var header := RegEx.create_from_string("^\\[sub_resource[^\\]]*id=\"([^\"]+)\"")
	var assignment := RegEx.create_from_string("^([a-zA-Z_][a-zA-Z0-9_]*)\\s*=\\s*")
	for raw in FileAccess.get_file_as_string(path).split("\n"):
		if raw.begins_with("[resource]"):
			block = ""
			by_block[block] = {}
			continue
		var h: RegExMatch = header.search(raw)
		if h != null:
			block = h.get_string(1)
			by_block[block] = {}
			continue
		if raw.begins_with("["):
			continue
		var a: RegExMatch = assignment.search(raw)
		if a != null and by_block.has(block):
			# Record the dictionary style too, per property. The corpus is split
			# on this and the split is not even: fourteen of its fifteen
			# dictionaries are written inline (`{&"scrap_plating": 4}`) and only
			# first_coat.tres spreads one over three lines. Preserving each
			# file's own choice beats picking a side and reflowing the other.
			var rest: String = raw.substr(a.get_end(0)).strip_edges()
			by_block[block][a.get_string(1)] = {
				"inline": not (rest.begins_with("{") and not rest.ends_with("}")),
				# A float property written as a bare integer: numbered.tres has
				# `reward_regard = 8` where the field is a float. Godot reads it
				# as 8.0 and every other file writes floats properly, so `8.0`
				# is arguably the better text -- but rewriting it is still a diff
				# in a file nobody asked us to change, so the shorthand is kept.
				"bare": rest.is_valid_int(),
			}
	return by_block


## A pristine instance of the script, to tell "still at its default" from
## "deliberately set to the same value".
static func _defaults_for(script: Script, ctx: _Ctx) -> Object:
	var key: String = script.resource_path
	if not ctx.defaults.has(key):
		ctx.defaults[key] = script.new()
	return ctx.defaults[key]


static func _properties(res: Resource, ctx: _Ctx, script_id: String, block: String) -> String:
	var out: String = "script = ExtResource(\"%s\")\n" % script_id
	# No template (a brand new file) means write everything; the author has not
	# expressed a preference yet.
	var known: bool = ctx.template.has(block)
	var present: Dictionary = ctx.template.get(block, {})
	var defaults: Object = _defaults_for(res.get_script(), ctx)
	for p in res.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		if not (p.usage & PROPERTY_USAGE_STORAGE):
			continue
		var value: Variant = res.get(p.name)
		if known and not present.has(String(p.name)):
			var default_value: Variant = defaults.get(p.name)
			if _equal(value, default_value):
				continue
		# Inline is the majority style, so it is also the default for properties
		# and files with no precedent.
		var style: Dictionary = present.get(String(p.name), {})
		ctx.inline_dict = bool(style.get("inline", true))
		ctx.bare_float = bool(style.get("bare", false))
		# The null-Object exception: `weapon_scene` simply is not there on items
		# that have no weapon. Writing `weapon_scene = null` would be valid but
		# would diff every non-weapon item in the repo.
		#
		# Test against the property's declared type, not the value's: a null
		# object reports typeof() == TYPE_NIL, so checking the value would never
		# match and every armour piece would grow a `weapon_scene = null` line.
		if p.type == TYPE_OBJECT and value == null:
			continue
		out += "%s = %s\n" % [p.name, _value(value, ctx)]
	return out


## Value equality for the "is this still the default?" test. Godot's == already
## does the right thing for arrays and dictionaries (deep compare), but two
## distinct Resource instances are never ==, so those are compared by the file
## they point at -- an inlined sub-resource is never "still default" and falls
## through to false, which is the safe answer: it gets written.
static func _equal(a: Variant, b: Variant) -> bool:
	if a is Resource or b is Resource:
		if a == null or b == null:
			return a == null and b == null
		var pa: String = (a as Resource).resource_path
		return not pa.is_empty() and pa == (b as Resource).resource_path
	if a is float and b is float:
		return is_equal_approx(a, b)
	return a == b


static func _value(v: Variant, ctx: _Ctx) -> String:
	match typeof(v):
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "true" if v else "false"
		TYPE_INT:
			return str(v)
		TYPE_FLOAT:
			# Keep an integer-looking float that the author wrote without a
			# decimal point, as long as it is still a whole number. Edit it to
			# 8.5 and it writes 8.5.
			if ctx.bare_float and is_equal_approx(v, roundf(v)) and absf(v) < 1e15:
				return str(int(v))
			return _float(v)
		TYPE_STRING:
			return _string(v)
		TYPE_STRING_NAME:
			return "&%s" % _string(String(v))
		TYPE_VECTOR2:
			return "Vector2(%s, %s)" % [_float(v.x), _float(v.y)]
		TYPE_VECTOR3:
			return "Vector3(%s, %s, %s)" % [_float(v.x), _float(v.y), _float(v.z)]
		TYPE_COLOR:
			return "Color(%s, %s, %s, %s)" % [_float(v.r), _float(v.g), _float(v.b), _float(v.a)]
		TYPE_OBJECT:
			return _object(v, ctx)
		TYPE_DICTIONARY:
			return _dictionary(v, ctx)
		TYPE_ARRAY:
			return _array(v, ctx)
		TYPE_PACKED_STRING_ARRAY:
			return "PackedStringArray(%s)" % _joined(v, ctx)
		TYPE_PACKED_INT32_ARRAY:
			return "PackedInt32Array(%s)" % _joined(v, ctx)
		TYPE_PACKED_FLOAT32_ARRAY:
			return "PackedFloat32Array(%s)" % _joined(v, ctx)
	push_error("TresWriter: no rule for %s (type %d)" % [v, typeof(v)])
	return "null"


## Godot's own float formatting: whole numbers keep a trailing `.0` (`weight =
## 5.0`), everything else prints shortest-round-trip (`armour = 0.18`). Plain
## str() would give "5", which loads fine but diffs against every existing file.
static func _float(f: float) -> String:
	if is_inf(f) or is_nan(f):
		return str(f)
	var s: String = String.num(f, 10).trim_suffix("0")
	while s.contains(".") and s.ends_with("0") and not s.ends_with(".0"):
		s = s.trim_suffix("0")
	if not s.contains("."):
		s += ".0"
	if s.ends_with("."):
		s += "0"
	return s


## Real newlines stay real -- the .tres format keeps multi-line descriptions
## literal inside the quotes rather than escaping them to \n.
static func _string(s: String) -> String:
	return "\"%s\"" % s.replace("\\", "\\\\").replace("\"", "\\\"")


static func _object(v: Variant, ctx: _Ctx) -> String:
	var res := v as Resource
	if res == null:
		push_error("TresWriter: cannot write non-Resource object %s" % v)
		return "null"
	# A resource that is its own file (scrap_rifle.tscn) is an external
	# reference. A resource that came out of a [sub_resource] block is NOT,
	# even though it also has a non-empty resource_path: Godot hands it back
	# as "<owning file>::<id>". Treating that as external writes a reference
	# to the very file being saved and drops the block it points at.
	if not res.resource_path.is_empty() and not res.resource_path.contains("::"):
		return "ExtResource(\"%s\")" % ctx.ext_id(_type_of(res), res.resource_path)
	return "SubResource(\"%s\")" % _inline_sub(res, ctx)


static func _type_of(res: Resource) -> String:
	if res is PackedScene:
		return "PackedScene"
	if res is Script:
		return "Script"
	if res is Texture2D:
		return "Texture2D"
	return res.get_class()


static func _inline_sub(res: Resource, ctx: _Ctx) -> String:
	var script: Script = res.get_script()
	if script == null:
		push_error("TresWriter: sub-resource %s has no script" % res)
		return ""
	# One block per instance. A dialogue tree points several nodes at the SAME
	# condition object; emitting it once per reference would both inflate the
	# file and split one shared condition into independent copies, so editing it
	# later would only affect one of the nodes that used to share it.
	var key: int = res.get_instance_id()
	if ctx.sub_by_instance.has(key):
		return ctx.sub_by_instance[key]
	if ctx.in_progress.has(key):
		push_error("TresWriter: reference cycle through %s" % res)
		return ctx.in_progress[key]

	var script_id: String = ctx.ext_id("Script", script.resource_path)
	var hint: String = _hint_for("Script", script.resource_path)

	# Recover the author's original id when this block came from a file. The
	# ids are meaningful ("obj_repair", not "objective_1") and Godot preserves
	# them on the resource_path as "<file>::<id>", so an edited quest keeps the
	# slug its author chose instead of renaming it on every save.
	var id: String = res.resource_path.get_slice("::", 1) if res.resource_path.contains("::") else ""
	if id.is_empty():
		id = ctx.next_sub_id(hint)
	ctx.in_progress[key] = id

	# Build the body BEFORE appending our own block. The recursion appends any
	# nested blocks as it goes, so children land ahead of their parent -- which
	# is what the format needs: the text parser resolves SubResource() against
	# what it has already read, so a forward reference does not load.
	var body: String = _properties(res, ctx, script_id, id)
	ctx.in_progress.erase(key)
	ctx.sub_by_instance[key] = id
	ctx.sub.append({"id": id, "body": body})
	return id


static func _dictionary(d: Dictionary, ctx: _Ctx) -> String:
	if d.is_empty():
		return "{}"
	var inline: bool = ctx.inline_dict
	var parts: PackedStringArray = []
	for k in d:
		parts.append("%s: %s" % [_value(k, ctx), _value(d[k], ctx)])
	if inline:
		return "{%s}" % ", ".join(parts)
	return "{\n%s\n}" % ",\n".join(parts)


static func _array(a: Array, ctx: _Ctx) -> String:
	var inner: String = _joined(a, ctx)
	if not a.is_typed():
		return "[%s]" % inner
	# A typed Array[QuestObjective] serialises as Array[Resource] -- the .tres
	# format has no way to name a script class here, so Godot widens it to the
	# native base and re-narrows on load. Matching that is required, not a
	# shortcut.
	if a.get_typed_builtin() == TYPE_OBJECT:
		return "Array[Resource]([%s])" % inner
	return "Array[%s]([%s])" % [type_string(a.get_typed_builtin()), inner]


static func _joined(values: Variant, ctx: _Ctx) -> String:
	var parts: PackedStringArray = []
	for v in values:
		parts.append(_value(v, ctx))
	return ", ".join(parts)
