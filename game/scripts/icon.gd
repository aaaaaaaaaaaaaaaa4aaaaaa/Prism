## Small vector icon drawn with _draw(), so no icon font or image assets are needed.
extends Control

@export var icon := "home":
	set(v):
		icon = v
		queue_redraw()
@export var color := Color(0.956863, 0.968627, 1.0):
	set(v):
		color = v
		queue_redraw()
@export var line_width := 2.2


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if custom_minimum_size == Vector2.ZERO:
		custom_minimum_size = Vector2(24, 24)


func _draw() -> void:
	var s := minf(size.x, size.y)
	var o := (size - Vector2(s, s)) * 0.5
	var w := line_width * s / 24.0
	var c := color

	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * s / 24.0
	var L := func(a: Vector2, b: Vector2) -> void: draw_line(P.call(a.x, a.y), P.call(b.x, b.y), c, w, true)
	var A := func(cx: float, cy: float, r: float, a0: float, a1: float) -> void:
		draw_arc(P.call(cx, cy), r * s / 24.0, a0, a1, 32, c, w, true)
	var POLY := func(pts: Array, filled: bool) -> void:
		var arr := PackedVector2Array()
		for p in pts:
			arr.append(P.call(p.x, p.y))
		if filled:
			draw_colored_polygon(arr, c)
		else:
			arr.append(arr[0])
			draw_polyline(arr, c, w, true)

	match icon:
		"home":
			POLY.call([Vector2(4, 11), Vector2(12, 4), Vector2(20, 11)], false)
			L.call(Vector2(6, 10), Vector2(6, 20)); L.call(Vector2(18, 10), Vector2(18, 20))
			L.call(Vector2(6, 20), Vector2(18, 20))
		"maps":
			for y in [6.0, 12.0, 18.0]:
				draw_circle(P.call(5, y), 1.6 * s / 24.0, c)
				L.call(Vector2(9, y), Vector2(20, y))
		"hub", "download":
			L.call(Vector2(12, 3), Vector2(12, 15))
			L.call(Vector2(7, 10), Vector2(12, 15)); L.call(Vector2(17, 10), Vector2(12, 15))
			L.call(Vector2(4, 16), Vector2(4, 20)); L.call(Vector2(4, 20), Vector2(20, 20)); L.call(Vector2(20, 20), Vector2(20, 16))
		"visuals":
			A.call(12, 12, 8.5, PI * 1.1, PI * 1.9)
			A.call(12, 12, 8.5, PI * 0.1, PI * 0.9)
			draw_circle(P.call(12, 12), 3.2 * s / 24.0, c)
		"settings":
			A.call(12, 12, 5.5, 0, TAU)
			for k in 8:
				var a := TAU * k / 8.0
				L.call(Vector2(12, 12) + Vector2(cos(a), sin(a)) * 7.0, Vector2(12, 12) + Vector2(cos(a), sin(a)) * 10.0)
			draw_circle(P.call(12, 12), 1.8 * s / 24.0, c)
		"info":
			A.call(12, 12, 9.5, 0, TAU)
			L.call(Vector2(12, 11), Vector2(12, 17))
			draw_circle(P.call(12, 7.5), 1.4 * s / 24.0, c)
		"play":
			POLY.call([Vector2(7, 4), Vector2(20, 12), Vector2(7, 20)], true)
		"pause":
			draw_rect(Rect2(P.call(6, 4), Vector2(4, 16) * s / 24.0), c)
			draw_rect(Rect2(P.call(14, 4), Vector2(4, 16) * s / 24.0), c)
		"restart":
			A.call(12, 12, 7.5, -PI * 0.35, PI * 1.45)
			POLY.call([Vector2(14.5, 2.5), Vector2(19.5, 5.5), Vector2(14, 8.5)], true)
		"search":
			A.call(10, 10, 6, 0, TAU)
			L.call(Vector2(14.5, 14.5), Vector2(20, 20))
		"star":
			var pts: Array = []
			for k in 10:
				var r := 9.5 if k % 2 == 0 else 4.2
				var a := -PI / 2.0 + PI * k / 5.0
				pts.append(Vector2(12, 12.5) + Vector2(cos(a), sin(a)) * r)
			POLY.call(pts, true)
		"heart", "heart_outline":
			var hp: Array = []
			for k in 33:
				var t := TAU * k / 32.0
				var x := 16.0 * pow(sin(t), 3)
				var y := 13.0 * cos(t) - 5.0 * cos(2 * t) - 2.0 * cos(3 * t) - cos(4 * t)
				hp.append(Vector2(12 + x * 0.55, 11.5 - y * 0.55))
			POLY.call(hp, icon == "heart")
		"back":
			L.call(Vector2(19, 12), Vector2(5, 12))
			L.call(Vector2(5, 12), Vector2(11, 6)); L.call(Vector2(5, 12), Vector2(11, 18))
		"audio":
			POLY.call([Vector2(4, 9), Vector2(8, 9), Vector2(13, 5), Vector2(13, 19), Vector2(8, 15), Vector2(4, 15)], true)
			A.call(13, 12, 4.5, -PI / 3.5, PI / 3.5)
			A.call(13, 12, 8, -PI / 3.5, PI / 3.5)
		"controls":
			A.call(12, 12, 9, 0, TAU)
			A.call(12, 12, 3.5, 0, TAU)
			L.call(Vector2(12, 3), Vector2(12, 6)); L.call(Vector2(12, 18), Vector2(12, 21))
			L.call(Vector2(3, 12), Vector2(6, 12)); L.call(Vector2(18, 12), Vector2(21, 12))
		"display":
			POLY.call([Vector2(3, 5), Vector2(21, 5), Vector2(21, 16), Vector2(3, 16)], false)
			L.call(Vector2(9, 20), Vector2(15, 20)); L.call(Vector2(12, 16), Vector2(12, 20))
		"profile":
			A.call(12, 8, 4, 0, TAU)
			A.call(12, 21, 8, PI * 1.08, PI * 1.92)
		"clock":
			A.call(12, 12, 9, 0, TAU)
			L.call(Vector2(12, 12), Vector2(12, 7)); L.call(Vector2(12, 12), Vector2(16, 14))
		"check":
			L.call(Vector2(5, 12.5), Vector2(10, 17.5)); L.call(Vector2(10, 17.5), Vector2(19, 7))
		"close":
			L.call(Vector2(6, 6), Vector2(18, 18)); L.call(Vector2(18, 6), Vector2(6, 18))
		"plus":
			L.call(Vector2(12, 5), Vector2(12, 19)); L.call(Vector2(5, 12), Vector2(19, 12))
		"trash":
			L.call(Vector2(5, 7), Vector2(19, 7)); L.call(Vector2(10, 4), Vector2(14, 4))
			POLY.call([Vector2(7, 7), Vector2(17, 7), Vector2(16, 20), Vector2(8, 20)], false)
		"edit":
			L.call(Vector2(5, 19), Vector2(17, 7)); L.call(Vector2(15, 5), Vector2(19, 9))
			L.call(Vector2(5, 19), Vector2(5, 15))
		"prism_brand":
			# Brand mark: thin split prism, magenta left, cyan right, gold apex.
			var pal_m := Color(1.0, 0.165, 0.522)
			var pal_c := Color(0.0, 0.941, 1.0)
			var pal_g := Color(1.0, 0.902, 0.0)
			var ap: Vector2 = P.call(12, 3.5)
			var bl: Vector2 = P.call(2.5, 20)
			var br: Vector2 = P.call(21.5, 20)
			var bm: Vector2 = P.call(12, 20)
			var k := 0.22
			draw_line(ap, ap.lerp(bl, k), pal_g, w, true)
			draw_line(ap.lerp(bl, k), bl, pal_m, w, true)
			draw_line(ap, ap.lerp(br, k), pal_g, w, true)
			draw_line(ap.lerp(br, k), br, pal_c, w, true)
			draw_line(bl, bm, pal_m, w, true)
			draw_line(bm, br, pal_c, w, true)
			var sp := ap.lerp(bm, 0.26)
			draw_line(ap, sp, pal_g, w, true)
			draw_line(sp + Vector2(-w * 0.55, 0), bm + Vector2(-w * 0.55, 0), pal_m, w * 0.9, true)
			draw_line(sp + Vector2(w * 0.55, 0), bm + Vector2(w * 0.55, 0), pal_c, w * 0.9, true)
		"joystick":
			A.call(12, 12, 9, 0, TAU)
			draw_circle(P.call(12, 12), 4.0 * s / 24.0, c)
		"prism":
			POLY.call([Vector2(12, 3), Vector2(21, 19), Vector2(3, 19)], false)
			L.call(Vector2(12, 3), Vector2(14, 19))
		"exit":
			POLY.call([Vector2(4, 4), Vector2(13, 4), Vector2(13, 20), Vector2(4, 20)], false)
			L.call(Vector2(10, 12), Vector2(21, 12)); L.call(Vector2(17, 8), Vector2(21, 12)); L.call(Vector2(17, 16), Vector2(21, 12))
		"trophy":
			POLY.call([Vector2(7, 4), Vector2(17, 4), Vector2(16, 11), Vector2(12, 14), Vector2(8, 11)], false)
			L.call(Vector2(12, 14), Vector2(12, 18)); L.call(Vector2(8, 20), Vector2(16, 20))
		"image":
			POLY.call([Vector2(3, 5), Vector2(21, 5), Vector2(21, 19), Vector2(3, 19)], false)
			POLY.call([Vector2(5, 17), Vector2(10, 11), Vector2(14, 15), Vector2(16, 13), Vector2(19, 17)], true)
		_:
			A.call(12, 12, 8, 0, TAU)
