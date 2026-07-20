class_name LineChart
extends Control
## Minimal 0..1 line chart for the entropy simulator. Not a general charting
## library -- it draws what the world clock produces: a few series over N
## deaths, plus vertical markers for the deaths where something fell.

class Series extends RefCounted:
	var label: String
	var color: Color
	var points: PackedFloat32Array
	var width: float = 2.0

	func _init(label_: String, color_: Color, points_: PackedFloat32Array, width_: float = 2.0) -> void:
		label = label_
		color = color_
		points = points_
		width = width_


var series: Array[Series] = []
## [{x = int, color = Color, label = String}]
var markers: Array = []
var steps: int = 1
var y_label: String = ""

const _PAD_LEFT := 44.0
const _PAD_BOTTOM := 26.0
const _PAD_TOP := 12.0
const _PAD_RIGHT := 12.0


func _init() -> void:
	custom_minimum_size.y = 260
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func refresh(series_: Array[Series], markers_: Array, steps_: int) -> void:
	series = series_
	markers = markers_
	steps = maxi(steps_, 1)
	queue_redraw()


func _draw() -> void:
	var plot := Rect2(
		_PAD_LEFT, _PAD_TOP,
		maxf(size.x - _PAD_LEFT - _PAD_RIGHT, 1.0),
		maxf(size.y - _PAD_TOP - _PAD_BOTTOM, 1.0))
	draw_rect(plot, ToolTheme.BG)

	var font := ThemeDB.fallback_font
	# Horizontal gridlines at 0, .25, .5, .75, 1 -- siege and spread are both
	# 0..1, and 1.0 is the line where a hub falls.
	for i in 5:
		var t: float = i / 4.0
		var y: float = plot.position.y + plot.size.y * (1.0 - t)
		draw_line(Vector2(plot.position.x, y), Vector2(plot.end.x, y), ToolTheme.LINE, 1.0)
		draw_string(font, Vector2(4, y + 4), "%.2f" % t,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ToolTheme.TEXT_DIM)

	for m in markers:
		var x: float = plot.position.x + plot.size.x * (float(m.x) / float(steps))
		draw_line(Vector2(x, plot.position.y), Vector2(x, plot.end.y), m.color, 1.0)
		draw_string(font, Vector2(x + 3, plot.position.y + 12), m.label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, m.color)

	for s in series:
		if s.points.size() < 2:
			continue
		var pts := PackedVector2Array()
		for i in s.points.size():
			pts.append(Vector2(
				plot.position.x + plot.size.x * (float(i) / float(maxi(s.points.size() - 1, 1))),
				plot.position.y + plot.size.y * (1.0 - clampf(s.points[i], 0.0, 1.0)),
			))
		draw_polyline(pts, s.color, s.width, true)

	draw_string(font, Vector2(plot.end.x - 70, plot.end.y + 18), "%d deaths" % steps,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ToolTheme.TEXT_DIM)
	if not y_label.is_empty():
		draw_string(font, Vector2(4, plot.position.y - 2), y_label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 10, ToolTheme.TEXT_DIM)
