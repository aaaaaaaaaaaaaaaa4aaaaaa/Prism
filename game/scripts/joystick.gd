## Virtual analog side joystick. Fixed or floating origin, left or right side,
## adjustable radius / deadzone / response curve. Drawn with _draw(); the game
## forwards touch events to it (see game.gd).
extends Control

const PAL = preload("res://scripts/palette.gd")

var side := 0                 # 0 left, 1 right
var radius := 120.0
var deadzone := 0.08
var curve := 1.3
var floating := true

var active := false
var touch_index := -1
var origin := Vector2.ZERO
var thumb := Vector2.ZERO
## Shaped output, length 0..1 (after deadzone + curve), y up (grid space).
var value := Vector2.ZERO


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func configure() -> void:
	side = int(Settings.get_value("controls/joy_side"))
	radius = float(Settings.get_value("controls/joy_radius"))
	deadzone = float(Settings.get_value("controls/joy_deadzone"))
	curve = float(Settings.get_value("controls/joy_curve"))
	floating = bool(Settings.get_value("controls/joy_floating"))
	queue_redraw()


## Rest position of the stick (also used for the fixed mode).
func anchor() -> Vector2:
	var s := size
	var x := s.x * (0.13 if side == 0 else 0.87)
	return Vector2(clampf(x, radius + 24.0, s.x - radius - 24.0), s.y * 0.62)


## True if a touch at `pos` belongs to the joystick's half of the screen.
func owns(pos: Vector2) -> bool:
	return pos.x < size.x * 0.5 if side == 0 else pos.x >= size.x * 0.5


func press(index: int, pos: Vector2) -> void:
	active = true
	touch_index = index
	origin = pos if floating else anchor()
	move(pos)


func move(pos: Vector2) -> void:
	var d := pos - origin
	if d.length() > radius:
		d = d.normalized() * radius
		if floating:  # drag the base along so the thumb never "sticks"
			origin = pos - d
	thumb = origin + d
	# Screen y grows downward but the grid's y grows upward: push up = aim up.
	value = shape(Vector2(d.x, -d.y) / radius, deadzone, curve)
	queue_redraw()


func release() -> void:
	active = false
	touch_index = -1
	value = Vector2.ZERO
	queue_redraw()


## Deadzone rescale + response curve. Input/outputs are in the unit disc.
static func shape(v: Vector2, dz: float, crv: float) -> Vector2:
	var m := minf(v.length(), 1.0)
	if m <= dz or m <= 0.0:
		return Vector2.ZERO
	var t := (m - dz) / maxf(1.0 - dz, 0.001)
	return v.normalized() * pow(t, crv)


func _draw() -> void:
	var base := origin if active else anchor()
	var a := 1.0 if active else 0.35
	draw_circle(base, radius, Color(PAL.PANEL_SOLID, 0.35 * a))
	draw_arc(base, radius, 0, TAU, 64, Color(PAL.CYAN, 0.45 * a), 2.0, true)
	draw_arc(base, radius * maxf(deadzone, 0.04), 0, TAU, 24, Color(PAL.STEEL, 0.4 * a), 1.0, true)
	var t := thumb if active else base
	draw_circle(t, radius * 0.38, Color(PAL.CYAN, 0.22 * a))
	draw_arc(t, radius * 0.38, 0, TAU, 48, Color(PAL.ICE, 0.8 * a), 2.0, true)
