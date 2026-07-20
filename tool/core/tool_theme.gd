class_name ToolTheme
extends RefCounted
## Palette and small widget helpers, kept in one place so the panels look like
## one tool instead of six. Colours are pulled from the game's own fiction --
## dust, twilight, and the amber of a working cell -- so screenshots from the
## tool read as the same project.

const BG := Color("1c1a17")
const PANEL := Color("26241f")
const PANEL_HI := Color("312e28")
const LINE := Color("3d3a34")
const TEXT := Color("d6d0c4")
const TEXT_DIM := Color("8a8378")
const ACCENT := Color("e0b155")      # cell amber
const OK := Color("7fa650")
const WARN := Color("d98c3f")
const ERR := Color("c25450")

## Terrain ramp: buried dust up through exposed ridge rock.
const TERRAIN_LOW := Color("4a4238")
const TERRAIN_HIGH := Color("9a8b72")


static func apply_to(root: Control) -> void:
	var t := Theme.new()
	var font_size := 13

	t.set_font_size("font_size", "Label", font_size)
	t.set_color("font_color", "Label", TEXT)

	var btn := _flat(PANEL_HI)
	var btn_hover := _flat(LINE)
	var btn_press := _flat(ACCENT)
	t.set_stylebox("normal", "Button", btn)
	t.set_stylebox("hover", "Button", btn_hover)
	t.set_stylebox("pressed", "Button", btn_press)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", BG)
	t.set_font_size("font_size", "Button", font_size)

	t.set_stylebox("normal", "LineEdit", _flat(BG, 4))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", ACCENT)
	t.set_font_size("font_size", "LineEdit", font_size)

	t.set_stylebox("normal", "TextEdit", _flat(BG, 4))
	t.set_color("font_color", "TextEdit", TEXT)
	t.set_font_size("font_size", "TextEdit", font_size)

	t.set_stylebox("panel", "PanelContainer", _flat(PANEL))
	t.set_stylebox("panel", "Tree", _flat(BG, 4))
	t.set_color("font_color", "Tree", TEXT)
	t.set_font_size("font_size", "Tree", font_size)

	t.set_stylebox("tab_selected", "TabContainer", _flat(PANEL, 0, ACCENT))
	t.set_stylebox("tab_unselected", "TabContainer", _flat(BG))
	t.set_stylebox("panel", "TabContainer", _flat(PANEL))
	t.set_color("font_selected_color", "TabContainer", ACCENT)
	t.set_color("font_unselected_color", "TabContainer", TEXT_DIM)
	t.set_font_size("font_size", "TabContainer", font_size)

	root.theme = t


static func _flat(c: Color, radius: int = 3, top_accent: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = c
	s.corner_radius_top_left = radius
	s.corner_radius_top_right = radius
	s.corner_radius_bottom_left = radius
	s.corner_radius_bottom_right = radius
	s.content_margin_left = 8
	s.content_margin_right = 8
	s.content_margin_top = 4
	s.content_margin_bottom = 4
	if top_accent.a > 0.0:
		s.border_width_top = 2
		s.border_color = top_accent
	return s


## Section heading with a rule under it.
static func heading(text: String) -> VBoxContainer:
	var box := VBoxContainer.new()
	var l := Label.new()
	l.text = text.to_upper()
	l.add_theme_color_override("font_color", ACCENT)
	l.add_theme_font_size_override("font_size", 11)
	box.add_child(l)
	var rule := ColorRect.new()
	rule.color = LINE
	rule.custom_minimum_size.y = 1
	box.add_child(rule)
	return box


static func dim_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", TEXT_DIM)
	l.add_theme_font_size_override("font_size", 11)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l
