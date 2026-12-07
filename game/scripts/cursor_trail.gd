## Ribbon trail that follows the cursor on the Z = 0 plane (ImmediateMesh).
extends MeshInstance3D

var lifetime := 0.14
const WIDTH := 0.16

var _points: Array[Vector3] = []
var _times: Array[float] = []
var _clock := 0.0
var _im := ImmediateMesh.new()
var trail_material: ShaderMaterial


func _ready() -> void:
	mesh = _im
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail_material = ShaderMaterial.new()
	trail_material.shader = preload("res://shaders/cursor_trail.gdshader")
	material_override = trail_material
	extra_cull_margin = 16384.0


func push_point(p: Vector3, delta: float) -> void:
	_clock += delta
	if _points.is_empty() or _points[0].distance_to(p) > 0.004:
		_points.push_front(p)
		_times.push_front(_clock)
	elif not _times.is_empty():
		_times[0] = _clock
		_points[0] = p
	while not _times.is_empty() and _clock - _times[-1] > lifetime:
		_times.pop_back()
		_points.pop_back()
	_rebuild()


func _rebuild() -> void:
	_im.clear_surfaces()
	var n := _points.size()
	if n < 2:
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n:
		var p := _points[i]
		var dir: Vector3
		if i == 0:
			dir = _points[0] - _points[1]
		else:
			dir = _points[i - 1] - _points[i]
		dir.z = 0.0
		if dir.length_squared() < 1e-8:
			dir = Vector3.RIGHT
		var nrm := Vector3(-dir.y, dir.x, 0.0).normalized()
		var age := clampf((_clock - _times[i]) / lifetime, 0.0, 1.0)
		var w := WIDTH * (1.0 - age * 0.7)
		_im.surface_set_uv(Vector2(age, 0.0))
		_im.surface_add_vertex(p + nrm * w * 0.5)
		_im.surface_set_uv(Vector2(age, 1.0))
		_im.surface_add_vertex(p - nrm * w * 0.5)
	_im.surface_end()
