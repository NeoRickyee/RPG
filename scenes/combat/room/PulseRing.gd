class_name PulseRing
extends Node2D
## A ring that swells and shrinks forever, like a lens glinting or a ripple on water. It is drawn once; a looping
## tween scales it, so it costs no redraw.

var radius_min: float
var radius_max: float
var period_sec: float
var color: Color
## Line width at the middle of its swing.
var width: float
## Seconds into the swing it starts at, so rings side by side do not pulse together.
var phase_sec: float


func _init(p_radius_min: float, p_radius_max: float, p_period_sec: float, p_color: Color, p_width: float, p_phase_sec: float = 0.0) -> void:
	radius_min = p_radius_min
	radius_max = p_radius_max
	period_sec = p_period_sec
	color = p_color
	width = p_width
	phase_sec = p_phase_sec
	scale = Vector2.ONE * radius_min


func _ready() -> void:
	var tween: Tween = create_tween().set_loops()
	tween.tween_property(self, "scale", Vector2.ONE * radius_max, period_sec * 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(self, "scale", Vector2.ONE * radius_min, period_sec * 0.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.custom_step(fposmod(phase_sec, period_sec))


## A ring of radius 1, scaled to its radius.
func _draw() -> void:
	draw_arc(Vector2.ZERO, 1.0, 0.0, TAU, 24, color, width * 2.0 / (radius_min + radius_max))
