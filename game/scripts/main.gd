## App shell: live 3D tunnel background, top utility strip, screen router,
## slide-out settings drawer and the hand-off to gameplay.
extends Node

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const StageScript = preload("res://scripts/stage.gd")
const TopBarScript = preload("res://scripts/top_bar.gd")
const Dev = preload("res://scripts/dev.gd")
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
var _menu_music: AudioStreamPlayer
var _music_tween: Tween
var _loading: CanvasLayer = null
var _fps_label: Label = null

const TIPS := [
	"Trackpad: drag anywhere. Your thumb never covers the grid.",
	"Side stick lives in Settings > Controls, or the CTRL chip in Maps.",
	"Tech maps sit off the grid. Save them for when Hard feels easy.",
	"Holds: stay on the beam until it ends. Letting go breaks combo.",
	"Presets swap your whole loadout in one tap.",
	"Hidden fades notes early. +6% PP.",
	"Insane is where the 7-star sets live. Check the Extreme tab.",
	"Floaty aim? Drop Cursor Smoothing toward 0%.",
	"Consistently late? Results can fix your offset in one tap.",
	"Long intro? SKIP INTRO lands you two seconds before the first note.",
	"Color themes restyle notes, cursor and grid together.",
	"Frame drops? Lower Render Scale. The UI stays sharp.",
	"Can't pick? Random, top right of Maps.",
	"Read the pattern, not the note. Shapes repeat by the bar.",
]
var _last_mods: Dictionary = {}


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
	_build_background()
	_build_ui()
	_build_music()
	if Dev.enabled():
		_build_fps_overlay()
	go("home")
	_run_loading_screen()


# ------------------------------------------------------------------ loading screen

func _run_loading_screen() -> void:
	_loading = CanvasLayer.new()
	_loading.layer = 50
	add_child(_loading)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.theme = UI.make_theme()
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	_loading.add_child(root)
	var bg := ColorRect.new()
	bg.color = P.VOID
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var v := VBoxContainer.new()
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	v.custom_minimum_size = Vector2(520, 0)
	cc.add_child(v)
	var logo := UI.icon("prism_brand", 132, P.MAGENTA)
	logo.set("line_width", 1.0)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(logo)
	var title := UI.label("PRISM", 54, P.ICE)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_constant_override("outline_size", 0)
	v.add_child(title)
	var bar := UI.progress(0.0, P.CYAN, 6)
	v.add_child(bar)
	var status := UI.label("Starting up...", 15, P.STEEL)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(status)
	var tip := UI.label(TIPS[randi() % TIPS.size()], 14, Color(P.STEEL, 0.8))
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(tip)
	# Gentle breathing glow on the logo while loading.
	logo.pivot_offset = Vector2(66, 66)
	var pulse := logo.create_tween().set_loops()
	pulse.tween_property(logo, "scale", Vector2(1.06, 1.06), 0.8).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(logo, "scale", Vector2.ONE, 0.8).set_trans(Tween.TRANS_SINE)

	var started := Time.get_ticks_msec()
	var set_progress := func(val: float, text: String) -> void:
		var tw := bar.create_tween()
		tw.tween_property(bar, "value", val, 0.2)
		status.text = text
	set_progress.call(0.08, "Loading profiles...")
	await get_tree().process_frame
	set_progress.call(0.15, "Scanning song library...")
	await SongLibrary.scan_async(func(p: float) -> void:
		set_progress.call(0.15 + p * 0.65, "Scanning song library...  %d%%" % roundi(p * 100.0)))
	if current_name == "home":
		go("home")   # rebuild with the scanned library (Jump back in row)
	set_progress.call(0.85, "Warming up shaders...")
	await _warm_up_shaders()
	set_progress.call(1.0, "%d maps ready" % SongLibrary.songs.size())
	while Time.get_ticks_msec() - started < 1300:
		await get_tree().process_frame
	pulse.kill()
	var out := root.create_tween()
	out.tween_property(root, "modulate:a", 0.0, 0.45)
	await out.finished
	_loading.queue_free()
	_loading = null
	_update_music()
	if not bool(Settings.get_value("meta/onboarded")):
		show_onboarding()


## First-launch setup over the home screen (also reachable from Settings).
func show_onboarding() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 40
	add_child(layer)
	var ob: Control = load("res://scripts/onboarding.gd").new()
	ob.theme = UI.make_theme()
	ob.finished.connect(func() -> void:
		layer.queue_free()
		if current_name == "home":
			go("home"))
	layer.add_child(ob)


# ------------------------------------------------------------------ dev overlay

func _build_fps_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	_fps_label = UI.label("", 14, P.GOLD)
	_fps_label.position = Vector2(10, 6)
	_fps_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_fps_label.add_theme_constant_override("outline_size", 4)
	_fps_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_fps_label)


func _process(delta: float) -> void:
	if _fps_label == null:
		return
	_fps_label.visible = Dev.show_fps
	if Dev.show_fps:
		_fps_label.text = "%d FPS  ·  %.1f ms" % [Engine.get_frames_per_second(), delta * 1000.0]


## Renders one of everything the gameplay stage draws (note, hold beam, cursor,
## trail, burst particles, shockwave, miss flash) behind the loading screen, so the
## GPU compiles those pipelines now instead of stuttering on the first hit.
func _warm_up_shaders() -> void:
	var s := StageScript.new()
	add_child(s)
	await get_tree().process_frame
	var n: MeshInstance3D = s.acquire_note()
	s.place_note(n, Vector2.ZERO, -1.5, 1.0, 0.5, Vector2(1, 0))
	var h: MeshInstance3D = s.acquire_hold()
	s.place_hold(h, Vector2(1, 0), -1.5, -4.0, 1.0, true)
	s.set_cursor(Vector2(0.3, 0.2), 0.016)
	s.hit_fx(Vector2.ZERO)
	s.miss_fx()
	for i in 4:
		s.set_cursor(Vector2(0.3 + i * 0.05, 0.2), 0.016)
		s.update_fx(0.016, 1.0 + i * 0.016, 120.0)
		await get_tree().process_frame
	s.queue_free()
	await get_tree().process_frame


# ------------------------------------------------------------------ menu music

func _build_music() -> void:
	_menu_music = AudioStreamPlayer.new()
	var stream := load("res://audio/menu_loop.ogg") as AudioStreamOggVorbis
	if stream:
		stream.loop = true
	_menu_music.stream = stream
	_menu_music.volume_db = -60.0
	add_child(_menu_music)
	Settings.setting_changed.connect(func(key: String, _v: Variant) -> void:
		if key == "audio/menu_music":
			_update_music())


## Menu music plays on menus, fades out in Song Select (previews) and in gameplay.
func _update_music() -> void:
	if _menu_music == null or _menu_music.stream == null or _loading != null:
		return
	var vol := float(Settings.get_value("audio/menu_music"))
	var on := vol > 0.01 and current_name != "maps" and (game == null or not is_instance_valid(game))
	if not on and not _menu_music.playing:
		return
	if _music_tween:
		_music_tween.kill()
	_music_tween = create_tween()
	if on:
		if not _menu_music.playing:
			_menu_music.volume_db = -40.0
			_menu_music.play()
		_menu_music.stream_paused = false
		_music_tween.tween_property(_menu_music, "volume_db", Settings.linear_to_db_safe(vol), 1.0)
	elif _menu_music.playing:
		_music_tween.tween_property(_menu_music, "volume_db", -50.0, 0.6)
		_music_tween.tween_callback(func() -> void: _menu_music.stream_paused = true)


func _build_background() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -5
	add_child(layer)
	bg_container = SubViewportContainer.new()
	bg_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_container.stretch = true
	bg_container.stretch_shrink = 2   # the dimmed menu tunnel renders at half resolution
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
	dim.color = Color(P.VOID, 0.66)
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
	UiFx.apply_safe_area(v)   # keep the top bar and screens clear of notches
	_add_grain()
	top_bar = TopBarScript.new()
	top_bar.shell = self
	v.add_child(top_bar)
	host = Control.new()
	host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(host)


## Static film grain over everything at 3% opacity: takes the "flat digital" edge
## off the charcoal surfaces without any per-frame cost.
func _add_grain() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 60
	add_child(layer)
	var tr := TextureRect.new()
	tr.texture = UI.grain_texture()
	tr.stretch_mode = TextureRect.STRETCH_TILE
	tr.set_anchors_preset(Control.PRESET_FULL_RECT)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.modulate = Color(1, 1, 1, 0.03)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	layer.add_child(tr)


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
	# Slide-and-fade screen transition.
	scr.modulate.a = 0.0
	scr.position.y = 18.0
	var tw := scr.create_tween().set_parallel()
	tw.tween_property(scr, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT)
	tw.tween_property(scr, "position:y", 0.0, 0.38).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	_update_music()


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
	var audio := String(song.get("audio_path", ""))
	if audio == "" or not (ResourceLoader.exists(audio) or FileAccess.file_exists(audio)):
		if current != null:
			UI.toast(current, "Can't find this song's audio. Re-download it from the Hub.", P.CRIMSON)
		return
	if SongLibrary.ensure_notes(song).is_empty():   # notes are loaded only when a map is played
		if current != null:
			UI.toast(current, "This map file is damaged. Re-download it from the Hub.", P.CRIMSON)
		return
	if not _last_song.is_empty() and not is_same(_last_song, song):
		SongLibrary.drop_notes(_last_song)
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
	game.retry_requested.connect(func() -> void: game.call("restart_run"))
	add_child(game)
	_update_music()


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
