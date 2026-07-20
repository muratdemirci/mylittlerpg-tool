class_name CharacterPanel
extends HSplitContainer
## Build a Candidate and see what the numbers actually come out as.
##
## Every rule here is the game's, executed rather than copied: levelling runs
## through PlayerSaveData.award_xp(), attributes through spend_attribute_point(),
## skills through spend_skill_point(), and the readouts call compute_max_health()
## and carry_capacity(). If the game changes what Body does for carry weight,
## this panel changes with it and nobody has to remember to update a tool.
##
## One thing it deliberately does NOT do: assign CharacterState.data. That
## autoload's _process() ticks play_time and calls save() on an interval, so
## handing it a scratch character would spit save files out of a design tool.
## Skill gating goes through SkillDefinition.is_unlockable(player), which takes
## the player explicitly and needs no global state -- so the gate is the real
## one, with none of the side effects.

var _data: PlayerSaveData
var _level_spin: SpinBox
var _attr_box: VBoxContainer
var _skill_box: VBoxContainer
var _readout: RichTextLabel
var _pool_label: Label


func _init() -> void:
	split_offset = 380


func _ready() -> void:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 370
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	col.add_child(ToolTheme.heading("candidate"))
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = "level"
	l.custom_minimum_size.x = 110
	row.add_child(l)
	_level_spin = SpinBox.new()
	_level_spin.min_value = 1
	_level_spin.max_value = PlayerSaveData.LEVEL_CAP
	_level_spin.value = 1
	_level_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_level_spin.value_changed.connect(func(_v: float) -> void: _rebuild())
	row.add_child(_level_spin)
	col.add_child(row)
	col.add_child(ToolTheme.dim_label(
			"Levels are reached by awarding real XP, so the point grants are the game's: "
			+ "one skill point per level, one attribute point every four."))

	var reset := Button.new()
	reset.text = "Reset"
	reset.pressed.connect(_rebuild)
	col.add_child(reset)

	col.add_child(ToolTheme.heading("attributes"))
	_pool_label = ToolTheme.dim_label("")
	col.add_child(_pool_label)
	_attr_box = VBoxContainer.new()
	col.add_child(_attr_box)

	col.add_child(ToolTheme.heading("skills"))
	_skill_box = VBoxContainer.new()
	col.add_child(_skill_box)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)
	right.add_child(ToolTheme.heading("derived"))
	_readout = RichTextLabel.new()
	_readout.bbcode_enabled = true
	_readout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_readout)

	_rebuild()


func _rebuild() -> void:
	_data = PlayerSaveData.create_new(1)
	var target: int = int(_level_spin.value)
	var guard: int = 0
	while _data.level < target and not _data.is_at_cap() and guard < 500:
		guard += 1
		_data.award_xp(maxi(PlayerSaveData.xp_for_next_level(_data.level) - _data.xp, 1))
	_refresh()


func _refresh() -> void:
	_draw_attributes()
	_draw_skills()
	_draw_readout()


func _draw_attributes() -> void:
	for c in _attr_box.get_children():
		c.queue_free()
	_pool_label.text = "%d point(s) left to spend" % _data.attribute_points
	for id: Attributes.Id in Attributes.ALL:
		var row := HBoxContainer.new()
		var name := Label.new()
		name.text = Attributes.display_name(id)
		name.custom_minimum_size.x = 90
		row.add_child(name)

		var value := Label.new()
		value.text = str(_data.get_attribute(id))
		value.custom_minimum_size.x = 30
		value.add_theme_color_override("font_color", ToolTheme.ACCENT)
		row.add_child(value)

		var plus := Button.new()
		plus.text = "+"
		# spend_attribute_point() enforces the pool and the cap; the button just
		# reports what it refused.
		plus.disabled = _data.attribute_points <= 0 or _data.get_attribute(id) >= Attributes.MAXIMUM
		var attr: Attributes.Id = id
		plus.pressed.connect(func() -> void:
			if _data.spend_attribute_point(attr):
				_refresh()
		)
		row.add_child(plus)

		var bar := ProgressBar.new()
		bar.min_value = 0
		bar.max_value = Attributes.MAXIMUM
		bar.value = _data.get_attribute(id)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(90, 8)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(bar)
		_attr_box.add_child(row)


func _draw_skills() -> void:
	for c in _skill_box.get_children():
		c.queue_free()
	var header := ToolTheme.dim_label("%d skill point(s) left" % _data.skill_points)
	_skill_box.add_child(header)

	for branch: SkillBranch.Id in SkillBranch.ALL:
		var points: int = _data.get_branch_points(branch)
		var tier: int = SkillBranch.tier_unlocked(points)
		var title := Label.new()
		title.text = "%s — %d pts, tier %d" % [SkillBranch.display_name(branch), points, tier]
		title.add_theme_color_override("font_color", ToolTheme.ACCENT)
		_skill_box.add_child(title)
		var gate := ToolTheme.dim_label("tier 2 at %d · tier 3 at %d"
				% [SkillBranch.TIER_2_THRESHOLD, SkillBranch.TIER_3_THRESHOLD])
		_skill_box.add_child(gate)

		for skill: SkillDefinition in SkillCatalog.skills_in_branch(branch):
			var row := HBoxContainer.new()
			var owned: bool = _data.has_skill(skill.skill_id)
			var btn := Button.new()
			btn.text = "%s  (t%d)" % [skill.display_name, skill.tier]
			btn.tooltip_text = skill.description
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			# The real gate, evaluated against this scratch character.
			var unlockable: bool = skill.is_unlockable(_data)
			btn.disabled = owned or not unlockable or _data.skill_points <= 0
			if owned:
				btn.add_theme_color_override("font_color", ToolTheme.OK)
				btn.text = "✓ " + btn.text
			elif not unlockable:
				btn.add_theme_color_override("font_color", ToolTheme.TEXT_DIM)
			var b: SkillBranch.Id = branch
			var sid: StringName = skill.skill_id
			btn.pressed.connect(func() -> void:
				if _data.spend_skill_point(b, sid):
					_refresh()
			)
			row.add_child(btn)
			_skill_box.add_child(row)


func _draw_readout() -> void:
	var lines: Array[String] = []
	lines.append("[color=#8a8378]level[/color]  [color=#e0b155]%d[/color]   [color=#8a8378]xp[/color] %d"
			% [_data.level, _data.xp])
	lines.append("[color=#8a8378]max health[/color]  [color=#e0b155]%.0f[/color]   [color=#8a8378](Body drives this)[/color]"
			% _data.compute_max_health())
	lines.append("[color=#8a8378]carry capacity[/color]  [color=#e0b155]%.1f[/color]"
			% _data.carry_capacity())
	lines.append("[color=#8a8378]cells[/color]  %d" % _data.cells)
	lines.append("")

	lines.append("[color=#8a8378]attributes[/color]")
	for id: Attributes.Id in Attributes.ALL:
		lines.append("   %-8s %d" % [Attributes.display_name(id), _data.get_attribute(id)])
	lines.append("")

	lines.append("[color=#8a8378]skills taken[/color]")
	if _data.unlocked_skills.is_empty():
		lines.append("   [color=#8a8378]none[/color]")
	for sid in _data.unlocked_skills:
		var skill: SkillDefinition = SkillCatalog.get_skill(sid)
		if skill == null:
			continue
		var detail: String = ""
		if skill.tier == 3 and not String(skill.strong_against).is_empty():
			# GDD 5.3: no capstone answers everything. Surfacing the pairing here
			# is the whole point of the design-audit fields.
			detail = "  [color=#7fa650]strong vs %s[/color]  [color=#c25450]useless vs %s[/color]" % [
				skill.strong_against, skill.useless_against,
			]
		lines.append("   %s  [color=#8a8378]t%d %s[/color]%s" % [
			skill.display_name, skill.tier, SkillBranch.display_name(skill.branch), detail,
		])
	lines.append("")

	# The kit is equipped, not carried: _give_starting_kit() adds each piece and
	# immediately equips it, which moves it out of `items` and into `equipped`.
	# Listing only `items` showed an empty bag for a Candidate wearing boots.
	lines.append("[color=#8a8378]starting kit[/color]  [color=#8a8378](scrap, always — GDD 5.2 forbids inheritance)[/color]")
	var inv: Inventory = _data.ensure_inventory()
	var shown := 0
	for slot in inv.equipped:
		var equipped: ItemInstance = inv.equipped[slot]
		if equipped == null:
			continue
		shown += 1
		lines.append("   [color=#7fa650]equipped[/color]  %s" % _item_line(equipped))
	for item: ItemInstance in inv.items:
		shown += 1
		lines.append("   [color=#8a8378]carried[/color]   %s" % _item_line(item))
	if shown == 0:
		lines.append("   [color=#8a8378]nothing[/color]")

	_readout.text = "\n".join(lines)


func _item_line(item: ItemInstance) -> String:
	var def: ItemDefinition = ItemCatalog.get_definition(item.definition_id)
	var label: String = def.display_name if def != null else String(item.definition_id)
	return "%s ×%d" % [label, item.quantity]
