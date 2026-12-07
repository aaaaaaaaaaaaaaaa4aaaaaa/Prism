## Updates / Changelog: Public and Dev channels, paged release cards with a banner.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")

var shell: Node
var _data := {}
var _channel := "public"
var _index := 0
var _card: VBoxContainer
var _date: Label


func _ready() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/changelog.json"))
	_data = parsed if typeof(parsed) == TYPE_DICTIONARY else {"public": [], "dev": []}
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cc)
	var outer := PanelContainer.new()
	outer.custom_minimum_size = Vector2(minf(get_viewport_rect().size.x - 80.0, 980.0), minf(get_viewport_rect().size.y - 110.0, 620.0))
	cc.add_child(outer)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	outer.add_child(v)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	v.add_child(head)
	head.add_child(UI.icon("info", 24, P.CYAN))
	var hv := VBoxContainer.new()
	hv.add_theme_constant_override("separation", -2)
	head.add_child(hv)
	hv.add_child(UI.label("Changelog", 26, P.ICE))
	hv.add_child(UI.label("Track the latest changes to Prism across release channels.", 14, P.STEEL))

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	v.add_child(tabs)
	var group := ButtonGroup.new()
	for ch in [["public", "Public", P.CYAN], ["dev", "Dev", Color("a54bff")]]:
		var entries: Array = _data.get(ch[0], [])
		var c := UI.chip("%s   %s" % [ch[1], entries[0]["date"] if not entries.is_empty() else ""], ch[0] == _channel, ch[2], 16)
		c.button_group = group
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key: String = ch[0]
		c.pressed.connect(func() -> void:
			_channel = key
			_index = 0
			_render())
		tabs.add_child(c)

	var pager := HBoxContainer.new()
	pager.alignment = BoxContainer.ALIGNMENT_CENTER
	pager.add_theme_constant_override("separation", 16)
	v.add_child(pager)
	var prev := UI.icon_button("back", "", 16, P.STEEL, 40)
	prev.pressed.connect(func() -> void: _page(1))
	pager.add_child(prev)
	_date = UI.label("", 18, P.ICE)
	pager.add_child(_date)
	var nxt := UI.icon_button("play", "", 14, P.STEEL, 40)
	nxt.pressed.connect(func() -> void: _page(-1))
	pager.add_child(nxt)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_card = VBoxContainer.new()
	_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card.add_theme_constant_override("separation", 8)
	scroll.add_child(_card)
	_render()


func _page(d: int) -> void:
	var entries: Array = _data.get(_channel, [])
	_index = clampi(_index + d, 0, maxi(entries.size() - 1, 0))
	_render()


func _render() -> void:
	for c in _card.get_children():
		c.queue_free()
	var entries: Array = _data.get(_channel, [])
	if entries.is_empty():
		_date.text = "—"
		return
	var e: Dictionary = entries[_index]
	_date.text = "%s  ·  %s" % [e.get("date", ""), _channel.capitalize()]
	_card.add_child(UI.label(e.get("version", ""), 24, P.ICE))
	# Banner: the Prism icon on a glowing panel.
	var banner := PanelContainer.new()
	var bsb := UI.accent_box(P.MAGENTA, 0.12, 16, 0.4)
	banner.add_theme_stylebox_override("panel", bsb)
	banner.custom_minimum_size = Vector2(0, 170)
	_card.add_child(banner)
	var bc := CenterContainer.new()
	banner.add_child(bc)
	var tr := TextureRect.new()
	tr.texture = preload("res://icons/icon.png")
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(140, 140)
	bc.add_child(tr)
	for note in e.get("notes", []):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var dot := UI.label("•", 18, P.CYAN)
		row.add_child(dot)
		var l := UI.label(str(note), 17, P.ICE)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		_card.add_child(row)
