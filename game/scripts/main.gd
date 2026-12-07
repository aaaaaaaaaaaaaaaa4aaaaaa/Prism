## Root screen manager: swaps between song select and gameplay.
extends Node

const SongSelectScene := preload("res://scenes/song_select.tscn")
const GameScene := preload("res://scenes/game.tscn")

var current: Node = null


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	get_tree().set_quit_on_go_back(false)
	show_song_select()


func _swap(node: Node) -> void:
	if current != null:
		current.queue_free()
	current = node
	add_child(node)


func show_song_select() -> void:
	var sel := SongSelectScene.instantiate()
	sel.play_requested.connect(start_game)
	_swap(sel)


func start_game(song: Dictionary) -> void:
	if song.is_empty():
		return
	var game := GameScene.instantiate()
	game.song = song
	game.exit_requested.connect(show_song_select)
	game.retry_requested.connect(func() -> void: start_game(song))
	_swap(game)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if what == NOTIFICATION_WM_GO_BACK_REQUEST and current != null and current.has_method("handle_back"):
			if current.handle_back():
				return
		get_tree().quit()
