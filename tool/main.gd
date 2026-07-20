extends Control
## Shell for the mylittlerpg authoring tool.
##
## This project is a second Godot project that shares the game's source through
## Windows directory junctions (res://scripts, res://resources, res://scenes all
## point into ../mylittlerpg). Everything the tool edits is the real thing --
## real ItemDefinition, real TerrainGenerator, real validate() -- so the tool
## cannot drift from the game's schema. See project.godot for the full note.
##
## Run tool/validate.tscn headless to check that the junction setup still holds.


func _ready() -> void:
	ToolTheme.apply_to(self)
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var bg := ColorRect.new()
	bg.color = ToolTheme.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 10
	root.offset_top = 8
	root.offset_right = -10
	root.offset_bottom = -8
	add_child(root)

	root.add_child(_header())

	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(tabs)

	_add(tabs, "Worldgen", WorldgenPanel.new())
	_add(tabs, "Items", ContentPanel.new(
			ItemCatalog.ITEM_DIR, &"item_id", func() -> Resource: return ItemDefinition.new()))
	_add(tabs, "Skills", ContentPanel.new(
			SkillCatalog.SKILL_DIR, &"skill_id", func() -> Resource: return SkillDefinition.new()))
	_add(tabs, "Quests", ContentPanel.new(
			"res://resources/quests", &"quest_id", func() -> Resource: return QuestDefinition.new()))
	# Recipes did not exist when this tool was written; the crafting system
	# landed in the game the same afternoon. Because the schema is shared rather
	# than mirrored, supporting it was this line -- the Inspector reads Recipe's
	# @exports and builds the form, and validate() supplies the rules.
	_add(tabs, "Recipes", ContentPanel.new(
			Crafting.RECIPE_DIR, &"recipe_id", func() -> Resource: return Recipe.new()))
	_add(tabs, "World Clock", EntropyPanel.new())
	_add(tabs, "Character", CharacterPanel.new())
	var models := ModelPanel.new()
	_add(tabs, "Models", models)

	_maybe_open_model(models)
	_maybe_capture(tabs)


## `--model=<path>` opens a file on launch, so the model viewer can be driven
## from the command line instead of only by hand.
func _maybe_open_model(models: ModelPanel) -> void:
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--model="):
			await get_tree().process_frame
			models.load_model(arg.trim_prefix("--model="))
			return


## `--shot=<path>` renders a tab and writes a PNG, for checking the UI without a
## human at the window. `--shot-tab=<n>` picks which one. Headless cannot do
## this -- there is no renderer -- so it needs a real window.
func _maybe_capture(tabs: TabContainer) -> void:
	var path := ""
	var tab := 0
	for arg in OS.get_cmdline_args():
		if arg.begins_with("--shot="):
			path = arg.trim_prefix("--shot=")
		elif arg.begins_with("--shot-tab="):
			tab = int(arg.trim_prefix("--shot-tab="))
	if path.is_empty():
		return
	tabs.current_tab = clampi(tab, 0, tabs.get_tab_count() - 1)
	# Let layout settle and the SubViewport render before grabbing anything.
	for i in 8:
		await get_tree().process_frame
	var image: Image = get_viewport().get_texture().get_image()
	var err: Error = image.save_png(path)
	print("shot %s -> %s" % [tabs.get_tab_title(tabs.current_tab), "OK" if err == OK else error_string(err)])
	get_tree().quit(0 if err == OK else 1)


func _add(tabs: TabContainer, title: String, panel: Control) -> void:
	panel.name = title
	tabs.add_child(panel)


func _header() -> Control:
	var row := HBoxContainer.new()
	var title := Label.new()
	title.text = "mylittlerpg"
	title.add_theme_color_override("font_color", ToolTheme.ACCENT)
	title.add_theme_font_size_override("font_size", 16)
	row.add_child(title)

	var sub := Label.new()
	sub.text = "  authoring tool"
	sub.add_theme_color_override("font_color", ToolTheme.TEXT_DIM)
	sub.add_theme_font_size_override("font_size", 16)
	sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sub)

	# Make the shared-source setup visible rather than a thing you have to
	# remember: every save from this window lands in the game repo.
	var linked := Label.new()
	linked.text = "editing ../mylittlerpg  ·  %d items  %d skills" % [
		ItemCatalog.all_definitions().size(), SkillCatalog.all_skills().size(),
	]
	linked.add_theme_color_override("font_color", ToolTheme.TEXT_DIM)
	linked.add_theme_font_size_override("font_size", 11)
	row.add_child(linked)
	return row
