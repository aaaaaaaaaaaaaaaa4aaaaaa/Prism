## App shell: live 3D tunnel background, top utility strip, screen router,
## slide-out settings drawer and the hand-off to gameplay.
extends Node

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const StageScript = preload("res://scripts/stage.gd")
const TopBarScript = preload("res://scripts/top_bar.gd")
const GameScene := preload("res://scenes/game.tscn")
const DrawerScene := preload("res://scenes/settings_drawer.tscn")
const SCREENS := {
	"home": preload("res://scenes/home.tscn"),
	"maps": preload("res://scenes/song_select.tscn"),
	"hub": preload("res://scenes/online_hub.tscn"),
	"visuals": preload("res://scenes/visuals.tscn"),
	"profiles": preload("res://scenes/profiles.tscn"),
	"info": preload("res://scenes/changelog.tscn"),
}

var bg_container: SubViewportContainer
var bg_viewport: SubViewport
var bg_stage: StageScript
var ui_layer: CanvasLayer
var ui_root: Control
var top_bar: Control
var host: Control
var drawer: Control = null
var current: Control = null
var current_name := ""
var game: Node = null
var _last_song: Dictionary = {}
var _last_mods: Dictionary = {}


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
	_build_background()
	_build_ui()
	go("home")


func _build_background() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -5
	add_child(layer)
	bg_container = SubViewportContainer.new()
	bg_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_container.stretch = true
	bg_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(bg_container)
	bg_viewport = SubViewport.new()
	bg_viewport.own_world_3d = true
	bg_viewport.handle_input_locally = false
	bg_viewport.gui_disable_input = true
	bg_container.add_child(bg_viewport)
	bg_stage = StageScript.new()
	bg_stage.autopilot = true
	bg_viewport.add_child(bg_stage)
	var dim := ColorRect.new()
	dim.color = Color(P.VOID, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(dim)


func _build_ui() -> void:
	ui_layer = CanvasLayer.new()
	ui_layer.layer = 1
	add_child(ui_layer)
	ui_root = Control.new()
	ui_root.theme = UI.make_theme()
	ui_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(ui_root)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.add_theme_constant_override("separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(v)
	top_bar = TopBarScript.new()
	top_bar.shell = self
	v.add_child(top_bar)
	host = Control.new()
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(host)


## Switch to a top-level screen: home, maps, hub, visuals, profiles, info.
func go(screen_name: String) -> void:
	if not SCREENS.has(screen_name):
		return
	_end_game()
	close_settings()
	if current != null:
		current.queue_free()
		current = null
	current_name = screen_name
	var scr: Control = SCREENS[screen_name].instantiate()
	scr.set("shell", self)
	scr.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(scr)
	current = scr
	top_bar.set_active(screen_name)
	# The visual customizer renders its own preview; pause the menu background there.
	_set_background_running(screen_name != "visuals")
	scr.modulate.a = 0.0
	var tw := scr.create_tween()
	tw.tween_property(scr, "modulate:a", 1.0, 0.18)


func _set_background_running(on: bool) -> void:
	bg_container.visible = on
	bg_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
	bg_stage.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED


func open_settings(section: String = "") -> void:
	if drawer != null:
		return
	drawer = DrawerScene.instantiate()
	drawer.set("shell", self)
	drawer.set("start_section", section)
	drawer.tree_exited.connect(func() -> void: drawer = null)
	ui_root.add_child(drawer)
	top_bar.set_active("settings")


func close_settings() -> void:
	if drawer != null and is_instance_valid(drawer):
		drawer.call("close")
	drawer = null
	if top_bar != null:
		top_bar.set_active(current_name)


func start_game(song: Dictionary, mods: Dictionary) -> void:
	if song.is_empty():
		return
	_last_song = song
	_last_mods = mods
	close_settings()
	if current != null:
		current.queue_free()
		current = null
	_end_game()
	ui_layer.visible = false
	_set_background_running(false)
	game = GameScene.instantiate()
	game.song = song
	game.mods = mods
	game.exit_requested.connect(func() -> void: go("maps"))
	game.retry_requested.connect(func() -> void: start_game.call_deferred(_last_song, _last_mods))
	add_child(game)


func _end_game() -> void:
	if game != null and is_instance_valid(game):
		game.queue_free()
	game = null
	if ui_layer != null:
		ui_layer.visible = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		get_tree().quit()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		handle_back()


func handle_back() -> void:
	if game != null and is_instance_valid(game):
		game.handle_back()
		return
	if drawer != null:
		close_settings()
		return
	if current != null and current.has_method("handle_back") and current.handle_back():
		return
	if current_name != "home":
		go("home")
	else:
		get_tree().quit()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE and game == null:
		handle_back()
