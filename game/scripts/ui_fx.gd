## Autoload "UiFx": modern touch feel for every menu.
## - Press "squish" animation + optional tap sound on every button.
## - Makes every ScrollContainer drag-scrollable on touch screens. Rows, panels, labels and buttons inside a scroll container are switched
## from MOUSE_FILTER_STOP to MOUSE_FILTER_PASS so a vertical finger drag reaches the
## ScrollContainer even when it starts on top of them. A tap that turns into a
## scroll no longer presses the button under the finger.
extends Node

const DEADZONE := 14
const PASS_TYPES := ["PanelContainer", "Panel", "MarginContainer", "VBoxContainer", "HBoxContainer",
	"GridContainer", "HFlowContainer", "VFlowContainer", "CenterContainer", "Label", "TextureRect",
	"ColorRect", "Control", "Button", "CheckButton", "CheckBox", "OptionButton"]

const Sfx = preload("res://scripts/sfx.gd")

var _start := Vector2.ZERO
var _moved := false
var _tap: AudioStreamPlayer


func _ready() -> void:
	get_tree().node_added.connect(_on_node_added)
	_tap = AudioStreamPlayer.new()
	_tap.stream = Sfx.ui_tap()
	_tap.max_polyphony = 3
	add_child(_tap)


func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.has_meta("uifx"):
		n.set_meta("uifx", true)
		var b := n as BaseButton
		b.button_down.connect(_squish.bind(b, 0.96))
		b.button_up.connect(_squish.bind(b, 1.0))
		b.pressed.connect(_play_tap)
	if n is ScrollContainer:
		(n as ScrollContainer).scroll_deadzone = DEADZONE
		return
	if not (n is Control):
		return
	var c := n as Control
	if c.mouse_filter != Control.MOUSE_FILTER_STOP or not (c.get_class() in PASS_TYPES):
		return
	if _scroll_ancestor(c) != null:
		c.mouse_filter = Control.MOUSE_FILTER_PASS


## Display safe area (notches, punch-hole cameras, rounded corners) as insets in
## canvas units: Vector4(left, top, right, bottom). Zero on desktops.
func safe_insets(vp: Viewport = null) -> Vector4:
	if vp == null:
		vp = get_viewport()
	var screen := Vector2(DisplayServer.screen_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if screen.x <= 0.0 or screen.y <= 0.0 or safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	var k := vp.get_visible_rect().size / screen
	return Vector4(maxf(safe.position.x, 0.0) * k.x, maxf(safe.position.y, 0.0) * k.y,
		maxf(screen.x - safe.end.x, 0.0) * k.x, maxf(screen.y - safe.end.y, 0.0) * k.y)


## Keeps a full-rect Control inside the safe area (re-applied on rotation/resize).
func apply_safe_area(c: Control, extra: float = 0.0) -> void:
	var fit := func() -> void:
		if not is_instance_valid(c):
			return
		var s := safe_insets(c.get_viewport())
		c.offset_left = s.x + (extra if s.x > 0.0 else 0.0)
		c.offset_top = s.y
		c.offset_right = -s.z - (extra if s.z > 0.0 else 0.0)
		c.offset_bottom = -s.w
	fit.call()
	c.get_viewport().size_changed.connect(fit)


func _squish(b: BaseButton, to: float) -> void:
	if not is_instance_valid(b) or not b.is_inside_tree():
		return
	b.pivot_offset = b.size * 0.5
	var tw := b.create_tween()
	# Press: quick expo dip. Release: springy BACK overshoot back to rest.
	if to < 1.0:
		tw.tween_property(b, "scale", Vector2(to, to), 0.07).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	else:
		tw.tween_property(b, "scale", Vector2(to, to), 0.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _play_tap() -> void:
	var s = get_node_or_null("/root/Settings")
	if s == null:
		return
	if bool(s.get_value("controls/haptics")):
		Input.vibrate_handheld(6)   # light tick under the thumb
	if not bool(s.get_value("audio/ui_sounds")):
		return
	_tap.volume_db = s.sfx_db() - 6.0
	_tap.play()


func _scroll_ancestor(n: Node) -> ScrollContainer:
	var p := n.get_parent()
	var depth := 0
	while p != null and depth < 24:
		if p is ScrollContainer:
			return p
		p = p.get_parent()
		depth += 1
	return null


## A finger drag that travels far enough inside a scroll container is a scroll, not
## a tap: the emulated mouse release that follows it is swallowed and replaced by a
## release far off-screen, so the button under the finger is not activated.
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		_start = event.position
		_moved = false
	elif event is InputEventScreenDrag:
		if not _moved and absf(event.position.y - _start.y) > DEADZONE * 1.5:
			var hovered := get_viewport().gui_get_hovered_control()
			_moved = hovered != null and _scroll_ancestor(hovered) != null
	elif event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT and _moved:
		_moved = false
		get_viewport().set_input_as_handled()
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = false
		e.position = Vector2(-10000, -10000)
		e.global_position = e.position
		get_viewport().push_input.call_deferred(e)
