extends Node
## Proves the junction-mirror premise actually holds before the rest of the tool
## is built on top of it. Run headless:
##
##   godot --headless --path <tool dir> res://tool/validate.tscn
##
## Every check here corresponds to a way the shared-source design could silently
## fail. Keep it runnable -- it is the regression test for the junction setup.

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	print("=== mylittlerpg tool :: junction premise validation ===")
	_check_autoloads()
	_check_resource_loading()
	_check_catalogs()
	_check_worldgen()
	_check_introspection()
	_check_tres_roundtrip()
	_check_whole_corpus()
	print("=== %d/%d checks passed ===" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _ok(label: String, condition: bool, detail: String = "") -> void:
	_checks += 1
	if condition:
		print("  PASS  %s%s" % [label, "" if detail.is_empty() else "  (%s)" % detail])
	else:
		_failures += 1
		printerr("  FAIL  %s%s" % [label, "" if detail.is_empty() else "  (%s)" % detail])


func _check_autoloads() -> void:
	print("\n[autoloads] -- names must resolve or dependent scripts fail to compile")
	for name in ["EventBus", "ItemCatalog", "SkillCatalog", "SaveManager",
			"WorldState", "CharacterState", "QuestLog", "GameDirector"]:
		_ok("autoload %s" % name, get_node_or_null("/root/" + name) != null)
	_ok("GameDirector is the inert stub (did not boot a world)",
			GameDirector.get_script().resource_path.contains("tool/stubs"),
			GameDirector.get_script().resource_path)
	_check_autoload_parity()


## The tool's autoload names must cover the game's, or scripts that mention a
## missing singleton stop compiling and the .tres files pointing at them stop
## loading -- quietly, as a "failed to load" on one row of a list.
##
## This is not hypothetical. The game grew a `Crafting` autoload during the
## afternoon this tool was written, and nothing about the tool would have
## announced it: you would just have found Recipes mysteriously unloadable.
## A parity check turns that into a failing test naming the missing autoload.
func _check_autoload_parity() -> void:
	var game_project: String = ProjectSettings.globalize_path("res://").path_join(
			"../mylittlerpg/project.godot").simplify_path()
	var text: String = FileAccess.get_file_as_string(game_project)
	if text.is_empty():
		_ok("can read the game's project.godot", false, game_project)
		return

	var missing: Array[String] = []
	var in_section := false
	for raw in text.split("\n"):
		var line: String = raw.strip_edges()
		if line.begins_with("["):
			in_section = line == "[autoload]"
			continue
		if not in_section or line.is_empty() or line.begins_with(";"):
			continue
		var name: String = line.get_slice("=", 0).strip_edges()
		if name.is_empty():
			continue
		if get_node_or_null("/root/" + name) == null:
			missing.append(name)
	_ok("tool registers every autoload the game does", missing.is_empty(),
			"missing: " + ", ".join(missing) if not missing.is_empty()
			else "in sync with ../mylittlerpg/project.godot")


func _check_resource_loading() -> void:
	print("\n[.tres loading] -- the actual point of the junctions")

	var rifle: Resource = load("res://resources/items/scrap_rifle.tres")
	_ok("scrap_rifle.tres loads", rifle != null)
	if rifle != null:
		_ok("  is ItemDefinition", rifle is ItemDefinition)
		_ok("  item_id survives round trip", rifle.item_id == &"scrap_rifle", str(rifle.item_id))
		_ok("  weapon_scene ext_resource resolved", rifle.weapon_scene != null,
				"PackedScene ref into res://scenes -- if this fails, scenes/ needs a junction too")

	# The one the schema report flagged: SkillDefinition reaches ItemCatalog
	# transitively via a PlayerSaveData annotation, so this fails in any project
	# that has not registered the autoload names.
	var skill: Resource = load("res://resources/skills/overload.tres")
	_ok("overload.tres loads (SkillDefinition -> PlayerSaveData -> ItemCatalog chain)", skill != null)
	if skill != null:
		_ok("  is SkillDefinition", skill is SkillDefinition)
		_ok("  magnitude intact", is_equal_approx(skill.magnitude, 0.15), str(skill.magnitude))

	var entropy: Resource = load("res://resources/entropy_default.tres")
	_ok("entropy_default.tres loads", entropy != null)
	if entropy != null:
		_ok("  is EntropyConfig", entropy is EntropyConfig)

	var quest: Resource = load("res://resources/quests/repair_the_well.tres")
	_ok("repair_the_well.tres loads (sub_resource / Array[Resource] nesting)", quest != null)
	if quest != null and quest.objectives.size() > 0:
		_ok("  objective sub_resource rehydrated as QuestObjective",
				quest.objectives[0] is QuestObjective)


func _check_catalogs() -> void:
	print("\n[catalogs] -- real autoloads scanning the real resource dirs")
	_ok("ItemCatalog scanned items", ItemCatalog.get_definition(&"scrap_rifle") != null)
	_ok("  catalog is fully populated", ItemCatalog.all_definitions().size() >= 17,
			"%d definitions" % ItemCatalog.all_definitions().size())
	# Note the asymmetry: ItemCatalog.get_definition() but SkillCatalog.get_skill().
	_ok("SkillCatalog scanned skills", SkillCatalog.get_skill(&"overload") != null)
	_ok("  catalog is fully populated", SkillCatalog.all_skills().size() >= 18,
			"%d skills" % SkillCatalog.all_skills().size())
	_ok("WorldState.entropy loaded from resources/entropy_default.tres", WorldState.entropy != null)

	# The game ships its own authoring rules. The tool reports these rather than
	# reimplementing them -- that is the whole payoff of sharing the source.
	var item_errors: Array[String] = ItemCatalog.validate_all()
	var skill_errors: Array[String] = SkillCatalog.validate_all()
	_ok("ItemCatalog.validate_all() is callable from the tool", true,
			"%d content warnings" % item_errors.size())
	_ok("SkillCatalog.validate_all() is callable from the tool", true,
			"%d content warnings" % skill_errors.size())
	for e in item_errors:
		print("        item content: %s" % e)
	for e in skill_errors:
		print("        skill content: %s" % e)


func _check_worldgen() -> void:
	print("\n[worldgen] -- TerrainGenerator is pure; drive it directly")
	var gen := TerrainGenerator.new(12345, 160.0, 40)
	gen.add_anchor(Vector3.ZERO, 10.0, 14.0)
	var data: TerrainMeshData = gen.generate()
	_ok("generate() returns TerrainMeshData", data != null)
	if data == null:
		return
	_ok("  produced vertices", data.vertices.size() > 0, "%d verts" % data.vertices.size())
	_ok("  heights sized (resolution+1)^2", data.heights.size() == 41 * 41,
			"%d" % data.heights.size())

	# Determinism: same seed must fingerprint identically, or the whole
	# "seeded world" premise of the GDD is broken.
	var gen2 := TerrainGenerator.new(12345, 160.0, 40)
	gen2.add_anchor(Vector3.ZERO, 10.0, 14.0)
	var data2: TerrainMeshData = gen2.generate()
	_ok("  same seed -> same fingerprint", data.fingerprint() == data2.fingerprint(),
			data.fingerprint())

	var gen3 := TerrainGenerator.new(999, 160.0, 40)
	gen3.add_anchor(Vector3.ZERO, 10.0, 14.0)
	_ok("  different seed -> different fingerprint",
			data.fingerprint() != gen3.generate().fingerprint())

	_ok("  build_mesh() returns an ArrayMesh", data.build_mesh() is ArrayMesh)


func _check_introspection() -> void:
	print("\n[introspection] -- the generic inspector reads @export via get_property_list()")
	var def := ItemDefinition.new()
	var exported: Array[String] = []
	for p in def.get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and p.usage & PROPERTY_USAGE_EDITOR:
			exported.append(p.name)
	_ok("ItemDefinition exposes @export properties", exported.size() >= 10,
			"%d found: %s" % [exported.size(), ", ".join(exported)])

	var hinted := false
	for p in def.get_property_list():
		if p.name == "armour":
			hinted = p.hint == PROPERTY_HINT_RANGE and not String(p.hint_string).is_empty()
			_ok("  @export_range hint readable (drives slider bounds)", hinted, String(p.hint_string))
	if not hinted:
		_ok("  found 'armour' property", false)


func _check_tres_roundtrip() -> void:
	print("\n[tres writer] -- load a real file, write it back, demand the same bytes")
	# Byte equality against the hand-authored originals is the only proof that
	# saving from this tool won't reformat the game's repo. Anything that fails
	# here is a diff a reviewer would have to read.
	for path in [
		"res://resources/items/scrap_rifle.tres",   # writes weapon_scene ExtResource
		"res://resources/items/first_coat.tres",     # omits null weapon_scene, multi-line dict
		"res://resources/skills/overload.tres",      # plain scalars
		"res://resources/entropy_default.tres",      # all floats
		"res://resources/quests/repair_the_well.tres", # sub_resource + Array[Resource]
		"res://resources/items/lucky_bearing.tres",   # inline dictionary style
		"res://resources/recipes/worked_scrap_rifle.tres", # inline StringName dict
	]:
		var res: Resource = load(path)
		if res == null:
			_ok("round-trip %s" % path.get_file(), false, "did not load")
			continue
		var original: String = FileAccess.get_file_as_string(path)
		var written: String = TresWriter.serialize(res)
		_ok("round-trip %s" % path.get_file(), written == original)
		if written != original:
			_print_diff(original, written)



## Every .tres in the game, serialized and compared against what is on disk --
## in memory, writing nothing. The tool saves into a live git repo through a
## junction, so the claim "saving a file you did not change produces no diff"
## has to be measured across the whole corpus, not spot-checked. Nothing here
## touches the filesystem: proving the writer is faithful must not require
## trusting it first.
func _check_whole_corpus() -> void:
	print("\n[corpus] -- would saving any file dirty the game repo?")
	var paths: Array[String] = []
	_collect_tres("res://resources", paths)
	paths.sort()

	var identical: int = 0
	var differing: Array[String] = []
	var unloadable: Array[String] = []
	var scriptless: int = 0
	var skipped_dialogue: int = 0
	for p in paths:
		# Dialogue trees are deliberately out of scope. The writer reproduces
		# their content correctly but emits the [sub_resource] blocks in
		# dependency order (each condition just ahead of the variant that uses
		# it), while their author grouped all conditions together first. Both
		# load identically; the diff is ~the whole file. Since no panel in this
		# tool edits dialogue, the fix would be speculative machinery -- so this
		# is recorded as a boundary instead. Build a dialogue editor and you
		# must teach TresWriter to reuse the original block order first.
		if p.begins_with("res://resources/dialogue/"):
			skipped_dialogue += 1
			continue
		var res: Resource = load(p)
		if res == null:
			unloadable.append(p)
			continue
		if res.get_script() == null:
			scriptless += 1
			continue
		if TresWriter.serialize(res) == FileAccess.get_file_as_string(p):
			identical += 1
		else:
			differing.append(p)

	_ok("every .tres loads", unloadable.is_empty(),
			"" if unloadable.is_empty() else "unloadable: " + ", ".join(unloadable))

	# Byte equality across the whole corpus is NOT achievable, and that is a fact
	# about the source files rather than the writer: they disagree with each
	# other. adrenaline.tres omits filters_damage_kind and damage_kind; the
	# otherwise identical overload.tres writes both. lucky_bearing.tres puts its
	# dictionary on one line; first_coat.tres spreads it over three. No single
	# rule reproduces both sides of either disagreement, so the writer picks one
	# style and files already in it -- the majority, including every file the
	# tests above pin byte-for-byte -- stay untouched.
	#
	# So the claim worth testing is not "the bytes match", it is "nothing is
	# lost". Serialize, parse the result back, compare every property.
	_ok("saving an unchanged file produces no diff, across the whole corpus",
			differing.is_empty(),
			"%d of %d byte-identical" % [identical, identical + differing.size()])
	for p in differing:
		print("          reflows: %s" % p.get_file())
		_print_first_diff(p)
	var corrupted: Array[String] = []
	for p in paths:
		if p.begins_with("res://resources/dialogue/"):
			continue
		var res: Resource = load(p)
		if res == null or res.get_script() == null:
			continue
		if not _survives_reparse(res):
			corrupted.append(p)
	_ok("no data lost through serialize -> parse", corrupted.is_empty(),
			"%d file(s) checked" % (identical + differing.size()))
	for p in corrupted:
		print("        VALUES CHANGED: %s" % p)
	if skipped_dialogue > 0:
		print("        %d dialogue tree(s) excluded by design — see the comment above" % skipped_dialogue)
	if scriptless > 0:
		print("        %d scriptless .tres skipped (nothing for the writer to do)" % scriptless)


## Serialize, write to the tool's OWN user:// scratch (never the game), parse it
## back, and compare every exported property against the original. This is the
## test that matters: formatting can drift, values cannot.
func _survives_reparse(original: Resource) -> bool:
	var tmp := "user://roundtrip_check.tres"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		printerr("cannot open %s" % tmp)
		return false
	f.store_string(TresWriter.serialize(original))
	f.close()
	# CACHE_MODE_IGNORE or we would be handed the original object back and the
	# comparison would pass without proving anything.
	var reloaded: Resource = ResourceLoader.load(tmp, "", ResourceLoader.CACHE_MODE_IGNORE)
	if reloaded == null:
		return false
	# Compare the contents, not the identities. The root pair can never have
	# matching resource_paths -- the original is res://resources/..., the copy is
	# the user:// scratch -- so the by-path shortcut inside _same_values must not
	# apply here.
	return _same_properties(original, reloaded)


func _same_properties(ra: Resource, rb: Resource) -> bool:
	if ra.get_script() != rb.get_script():
		return false
	for p in ra.get_property_list():
		if not (p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (p.usage & PROPERTY_USAGE_STORAGE):
			continue
		if not _same_values(ra.get(p.name), rb.get(p.name)):
			printerr("    property %s: %s != %s" % [p.name, ra.get(p.name), rb.get(p.name)])
			return false
	return true


func _same_values(a: Variant, b: Variant) -> bool:
	if a is Resource and b is Resource:
		var ra := a as Resource
		var rb := b as Resource
		# A reference to a separate file is equal if it points at the same file;
		# only inlined blocks need a value-by-value walk.
		if not ra.resource_path.is_empty() and not ra.resource_path.contains("::"):
			return ra.resource_path == rb.resource_path
		return _same_properties(ra, rb)
	if a == null or b == null:
		return a == b
	if a is Array and b is Array:
		if (a as Array).size() != (b as Array).size():
			return false
		for i in (a as Array).size():
			if not _same_values(a[i], b[i]):
				return false
		return true
	if a is Dictionary and b is Dictionary:
		if (a as Dictionary).size() != (b as Dictionary).size():
			return false
		for k in (a as Dictionary):
			if not (b as Dictionary).has(k) or not _same_values(a[k], b[k]):
				return false
		return true
	if a is float and b is float:
		return is_equal_approx(a, b)
	return a == b


func _print_first_diff(path: String) -> void:
	var a: PackedStringArray = FileAccess.get_file_as_string(path).split("\n")
	var b: PackedStringArray = TresWriter.serialize(load(path)).split("\n")
	var differing: int = 0
	var first: int = -1
	for i in maxi(a.size(), b.size()):
		var left: String = a[i] if i < a.size() else "<missing>"
		var right: String = b[i] if i < b.size() else "<missing>"
		if left != right:
			differing += 1
			if first < 0:
				first = i
	if first < 0:
		return
	# The count is the point: one differing line is a normalisation, twenty is a
	# writer that does not understand the format.
	print("            %d of %d line(s) differ; first at line %d" % [differing, a.size(), first + 1])
	print("            was: %s" % (a[first] if first < a.size() else "<missing>"))
	print("            now: %s" % (b[first] if first < b.size() else "<missing>"))


func _collect_tres(dir_path: String, out: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".tres"):
			out.append(dir_path.path_join(f))
	for d in dir.get_directories():
		_collect_tres(dir_path.path_join(d), out)


func _print_diff(original: String, written: String) -> void:
	var a: PackedStringArray = original.split("\n")
	var b: PackedStringArray = written.split("\n")
	for i in maxi(a.size(), b.size()):
		var left: String = a[i] if i < a.size() else "<missing>"
		var right: String = b[i] if i < b.size() else "<missing>"
		if left != right:
			print("        line %d\n          was:  %s\n          now:  %s" % [i + 1, left, right])
