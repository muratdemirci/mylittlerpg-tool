class_name EntropyPanel
extends HSplitContainer
## Tune the World Clock and watch what it does to the world.
##
## entropy_config.gd says the reason it is a Resource at all is that "the listed
## risk is that entropy ends up feeling punitive, and the mitigation is that its
## rate must be tunable without touching code." Tunable is only half of it --
## you also have to be able to *see* the consequence, which is 30 deaths away
## and spread across six hubs. That is what this panel is for: drag
## siege_per_death, watch which settlement folds first and on which death.
##
## The maths is the game's own: EntropyConfig.spread_for_death(),
## EntropyConfig.siege_for_hub() and HubState.apply_siege() are called directly.
## Only the loop around them is restated here rather than calling
## WorldState._advance_entropy(), because that path also writes save files,
## restocks vendors and can close the world -- none of which belongs in a
## what-if. The loop is kept a line-for-line mirror of _advance_entropy(); if
## you change the order of operations there, change it here.

const CONFIG_PATH := "res://resources/entropy_default.tres"

## Hub identity is authored in hub_catalog.gd as a const block, not as .tres.
## That is a deliberate call by its author -- "six entries. Six." -- so this
## panel reads the catalog and does not offer to rewrite it. What it does offer
## is the thing you would actually have wanted a hub editor for: seeing how
## exposure and population decide who dies first.
var _config: EntropyConfig
var _chart: LineChart
var _summary: RichTextLabel
var _status: Label
var _deaths_spin: SpinBox
var _repaired: Dictionary = {}
var _inspector: Inspector


func _init() -> void:
	split_offset = 360


func _ready() -> void:
	_config = load(CONFIG_PATH)
	if _config == null:
		_config = EntropyConfig.new()

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.x = 350
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	col.add_child(ToolTheme.heading("entropy config"))
	col.add_child(ToolTheme.dim_label("resources/entropy_default.tres"))
	_inspector = Inspector.new()
	_inspector.changed.connect(func(_p: StringName, _v: Variant) -> void:
		_save_button.disabled = false
		_simulate()
	)
	col.add_child(_inspector)
	_inspector.edit(_config)

	_save_button = Button.new()
	_save_button.text = "Save entropy_default.tres"
	_save_button.disabled = true
	_save_button.pressed.connect(_on_save)
	col.add_child(_save_button)

	col.add_child(ToolTheme.heading("scenario"))
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = "deaths"
	l.custom_minimum_size.x = 110
	row.add_child(l)
	_deaths_spin = SpinBox.new()
	_deaths_spin.min_value = 1
	_deaths_spin.max_value = 200
	_deaths_spin.value = 40
	_deaths_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deaths_spin.value_changed.connect(func(_v: float) -> void: _simulate())
	row.add_child(_deaths_spin)
	col.add_child(row)

	col.add_child(ToolTheme.dim_label(
			"A repaired well is the only real defence, and it outlives the Player who "
			+ "repaired it. Tick the ones a Candidate got to."))
	for id in HubCatalog.settlements():
		var cb := CheckBox.new()
		cb.text = "%s  ·  well repaired" % HubCatalog.display_name(id)
		_repaired[id] = false
		var hub_id: StringName = id
		cb.toggled.connect(func(on: bool) -> void:
			_repaired[hub_id] = on
			_simulate()
		)
		col.add_child(cb)

	_status = ToolTheme.dim_label("")
	col.add_child(_status)

	# --- right: results
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(right)
	right.add_child(ToolTheme.heading("siege pressure per settlement"))
	_chart = LineChart.new()
	_chart.y_label = "pressure / spread"
	right.add_child(_chart)
	_summary = RichTextLabel.new()
	_summary.bbcode_enabled = true
	_summary.fit_content = true
	_summary.custom_minimum_size.y = 190
	right.add_child(_summary)

	_simulate()


var _save_button: Button


## Colour per hub, stable across runs so the chart and the summary agree.
func _hub_color(index: int) -> Color:
	const WHEEL := [
		Color("e0b155"), Color("7fa650"), Color("c25450"),
		Color("6f9dc7"), Color("b072c4"), Color("d98c3f"),
	]
	return WHEEL[index % WHEEL.size()]


func _simulate() -> void:
	var deaths: int = int(_deaths_spin.value)
	var hubs: Dictionary = {}
	var order: Array[StringName] = HubCatalog.settlements()
	for id in order:
		hubs[id] = HubCatalog.make_initial_state(id)

	var spread: float = 0.0
	var clock: int = 0
	var spread_points := PackedFloat32Array([0.0])
	var siege_points: Dictionary = {}
	var pop_ratio: Dictionary = {}
	var fell_at: Dictionary = {}
	for id in order:
		siege_points[id] = PackedFloat32Array([0.0])

	for step in deaths:
		# Mirrors WorldState._advance_entropy(): clock first, then spread, then
		# siege per standing settlement.
		clock += 1
		var delta: float = _config.spread_for_death(clock, spread)
		if delta > 0.0:
			spread = clampf(spread + delta, 0.0, 1.0)
		for id in order:
			var hub: HubState = hubs[id]
			if hub.standing:
				var siege: float = _config.siege_for_hub(hub, spread, _repaired.get(id, false))
				if siege > 0.0 and hub.apply_siege(siege) and not fell_at.has(id):
					fell_at[id] = clock
			siege_points[id].append(hub.siege_pressure)
		spread_points.append(spread)

	for id in order:
		pop_ratio[id] = (hubs[id] as HubState).population_ratio()

	var series: Array[LineChart.Series] = [
		LineChart.Series.new("swarm spread", ToolTheme.TEXT, spread_points, 3.0),
	]
	var markers: Array = []
	for i in order.size():
		var id: StringName = order[i]
		series.append(LineChart.Series.new(HubCatalog.display_name(id), _hub_color(i), siege_points[id]))
		if fell_at.has(id):
			markers.append({"x": fell_at[id], "color": _hub_color(i), "label": ""})
	_chart.refresh(series, markers, deaths)
	_write_summary(order, hubs, fell_at, pop_ratio, spread, deaths)


func _write_summary(order: Array[StringName], hubs: Dictionary, fell_at: Dictionary,
		pop_ratio: Dictionary, spread: float, deaths: int) -> void:
	var lines: Array[String] = []
	lines.append("[color=#8a8378]swarm spread after %d deaths[/color]  [color=#e0b155]%.2f[/color]"
			% [deaths, spread])

	var standing: int = 0
	for id in order:
		if (hubs[id] as HubState).standing:
			standing += 1
	var colour: String = "#7fa650" if standing > 1 else ("#d98c3f" if standing == 1 else "#c25450")
	lines.append("[color=#8a8378]settlements standing[/color]  [color=%s]%d of %d[/color]"
			% [colour, standing, order.size()])
	if standing == 0:
		# GDD 3.4: the Swarm taking every hub is a real ending, and a loss.
		lines.append("[color=#c25450]the world dies on death %d -- no hub is left to be born in[/color]"
				% _first_death_with_none_standing(fell_at, order))
	lines.append("")

	for i in order.size():
		var id: StringName = order[i]
		var hub: HubState = hubs[id]
		var swatch: String = _hub_color(i).to_html(false)
		var fate: String
		if fell_at.has(id):
			fate = "[color=#c25450]fell on death %d[/color]" % fell_at[id]
		else:
			fate = "[color=#8a8378]holding — siege %.2f, %d%% population[/color]" % [
				hub.siege_pressure, int(pop_ratio[id] * 100.0),
			]
		lines.append("[color=#%s]■[/color] %s  [color=#8a8378]exposure %.2f[/color]  %s" % [
			swatch, HubCatalog.display_name(id), HubCatalog.exposure_of(id), fate,
		])
	_summary.text = "\n".join(lines)


func _first_death_with_none_standing(fell_at: Dictionary, order: Array[StringName]) -> int:
	var last: int = 0
	for id in order:
		last = maxi(last, int(fell_at.get(id, 0)))
	return last


func _on_save() -> void:
	var err: Error = TresWriter.save_to(_config, CONFIG_PATH)
	if err != OK:
		_say("save failed: %s" % error_string(err), ToolTheme.ERR)
		return
	_save_button.disabled = true
	_say("saved %s — the running game picks this up on next world load" % CONFIG_PATH.get_file(),
			ToolTheme.OK)


func _say(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)
