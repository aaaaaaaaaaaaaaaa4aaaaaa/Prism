## Profiles & Rank: profile switcher/creator (rename, badge colour, delete),
## rank tier card with progress, career stats, top plays and recent runs.
extends Control

const UI = preload("res://scripts/ui_theme.gd")
const P = preload("res://scripts/palette.gd")
const Rank = preload("res://scripts/RankCalculator.gd")

var shell: Node
var _list: VBoxContainer
var _detail: VBoxContainer
var _selected_id := ""
var _tab := 0


func _ready() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 16)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	margin.add_child(row)

	var lp := PanelContainer.new()
	lp.custom_minimum_size = Vector2(360, 0)
	row.add_child(lp)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 10)
	lp.add_child(lv)
	var head := HBoxContainer.new()
	lv.add_child(head)
	head.add_child(UI.label("PROFILES", 22, P.CYAN))
	head.add_child(UI.spacer())
	var add := UI.icon_button("plus", "New", 16, P.ICE, 44)
	add.pressed.connect(func() -> void: _name_dialog("New profile", "", func(n: String) -> void:
		var p := ProfileManager.create_profile(n)
		_selected_id = p["id"]
		_refresh()))
	head.add_child(add)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lv.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)

	var rp := PanelContainer.new()
	rp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(rp)
	var rscroll := ScrollContainer.new()
	rscroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rp.add_child(rscroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 12)
	rscroll.add_child(_detail)

	_selected_id = ProfileManager.active()["id"]
	ProfileManager.profiles_changed.connect(_refresh)
	_refresh()


func _refresh() -> void:
	if ProfileManager.find(_selected_id).is_empty():
		_selected_id = ProfileManager.active()["id"]
	for c in _list.get_children():
		c.queue_free()
	for p in ProfileManager.profiles():
		_list.add_child(_profile_card(p))
	_fill_detail()


func _profile_card(p: Dictionary) -> Control:
	var is_active: bool = p["id"] == ProfileManager.active()["id"]
	var is_sel: bool = p["id"] == _selected_id
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, 72)
	var col := Color(p["badge_color"])
	var sb := UI.accent_box(col, 0.2 if is_sel else 0.06, 14, 0.9 if is_sel else 0.3)
	for st in ["normal", "hover", "pressed", "hover_pressed"]:
		b.add_theme_stylebox_override(st, sb)
	var h := HBoxContainer.new()
	h.set_anchors_preset(Control.PRESET_FULL_RECT)
	h.offset_left = 12
	h.offset_right = -12
	h.add_theme_constant_override("separation", 12)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(h)
	var av := UI.avatar(p["name"], p["badge_color"], 44)
	av.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(av)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	v.add_theme_constant_override("separation", -2)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.add_child(v)
	var n := UI.label(p["name"], 18, P.ICE)
	n.clip_text = true
	v.add_child(n)
	v.add_child(UI.label("%s  ·  %s" % [UI.format_pp(float(p["total_pp"])), p["rank_tier"]], 14, P.STEEL))
	if is_active:
		var a := UI.tier_badge({"name": "Active", "color": P.CYAN}, 12)
		a.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(a)
	var id: String = p["id"]
	b.pressed.connect(func() -> void:
		_selected_id = id
		_refresh())
	return b


func _fill_detail() -> void:
	for c in _detail.get_children():
		c.queue_free()
	var p := ProfileManager.find(_selected_id)
	if p.is_empty():
		return
	var is_active: bool = p["id"] == ProfileManager.active()["id"]
	var info := Rank.tier_info(float(p["total_pp"]))

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	_detail.add_child(head)
	head.add_child(UI.avatar(p["name"], p["badge_color"], 76))
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(hv)
	var nrow := HBoxContainer.new()
	nrow.add_theme_constant_override("separation", 8)
	hv.add_child(nrow)
	nrow.add_child(UI.label(p["name"], 32, P.ICE))
	var ren := UI.icon_button("edit", "", 16, P.STEEL, 40)
	ren.pressed.connect(func() -> void: _name_dialog("Rename profile", p["name"], func(n: String) -> void: ProfileManager.rename(p["id"], n)))
	nrow.add_child(ren)
	var created := Time.get_date_string_from_unix_time(int(p["created_at"]))
	hv.add_child(UI.label("Created %s" % created, 14, P.STEEL))
	var swatches := HBoxContainer.new()
	swatches.add_theme_constant_override("separation", 6)
	hv.add_child(swatches)
	for hex in ProfileManager.BADGE_COLORS:
		var sw := Button.new()
		sw.focus_mode = Control.FOCUS_NONE
		sw.custom_minimum_size = Vector2(32, 32)
		var on: bool = String(p["badge_color"]).to_lower() == String(hex).to_lower()
		var ssb := UI.accent_box(Color(hex), 0.85, 16, 1.0)
		ssb.border_color = P.ICE if on else Color(hex)
		ssb.set_border_width_all(3 if on else 1)
		for st in ["normal", "hover", "pressed"]:
			sw.add_theme_stylebox_override(st, ssb)
		var hx: String = hex
		sw.pressed.connect(func() -> void: ProfileManager.set_badge(p["id"], hx))
		swatches.add_child(sw)

	# Rank card
	var rank := PanelContainer.new()
	rank.add_theme_stylebox_override("panel", UI.accent_box(info["color"], 0.08, 16, 0.5))
	_detail.add_child(rank)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 8)
	rank.add_child(rv)
	var rr := HBoxContainer.new()
	rr.add_theme_constant_override("separation", 14)
	rv.add_child(rr)
	rr.add_child(UI.tier_badge(info, 20))
	rr.add_child(UI.label(UI.format_pp(float(p["total_pp"])), 28, P.ICE))
	rr.add_child(UI.spacer())
	var nxt := "Top tier" if String(info["next_name"]) == "" else "Next: %s at %.0f pp" % [info["next_name"], float(info["next_min"])]
	rr.add_child(UI.label(nxt, 15, P.STEEL))
	rv.add_child(UI.progress(float(info["progress"]), info["color"], 12))
	var tiers := HBoxContainer.new()
	tiers.add_theme_constant_override("separation", 4)
	rv.add_child(tiers)
	for i in Rank.TIERS.size():
		var t: Dictionary = Rank.TIERS[i]
		var tl := UI.label("%s\n%d" % [t["name"], int(t["min"])], 12, t["color"] if i <= int(info["index"]) else Color(P.STEEL, 0.5))
		tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tiers.add_child(tl)

	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 28)
	g.add_theme_constant_override("v_separation", 8)
	_detail.add_child(g)
	for pair in [["Plays", str(int(p["play_count"]))], ["Ranked plays", str(int(p.get("ranked_play_count", 0)))],
			["Total hits", str(int(p["total_hits"]))], ["Total misses", str(int(p["total_misses"]))],
			["Best accuracy", "%.2f%%" % (float(p["best_accuracy"]) * 100.0)], ["Max combo", "%dx" % int(p["max_combo_ever"])],
			["Maps played", str(p["scores"].size())], ["Favorites", str(p["favorites"].size())]]:
		var c := VBoxContainer.new()
		c.add_theme_constant_override("separation", -2)
		c.add_child(UI.label(pair[0], 13, P.STEEL))
		c.add_child(UI.label(pair[1], 20, P.ICE))
		g.add_child(c)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 10)
	_detail.add_child(actions)
	if not is_active:
		var act := UI.button("SET ACTIVE", 17, P.CYAN)
		act.pressed.connect(func() -> void: ProfileManager.switch_to(p["id"]))
		actions.add_child(act)
		var del := UI.icon_button("trash", "Delete", 16, P.CRIMSON, 48)
		del.pressed.connect(func() -> void: UI.confirm(self, "Delete %s?" % p["name"], "This profile and all of its scores are removed from this device.", "Delete", func() -> void: ProfileManager.delete_profile(p["id"])))
		actions.add_child(del)
	else:
		actions.add_child(UI.label("This is the active profile. Switch to another one to delete it.", 14, P.STEEL))
	actions.add_child(UI.spacer())
	var reset := UI.button("Reset scores", 15, P.CRIMSON)
	reset.pressed.connect(func() -> void: UI.confirm(self, "Reset scores?", "Erase the scores, PP and history of %s." % p["name"], "Erase", func() -> void: ProfileManager.reset_scores(p["id"])))
	actions.add_child(reset)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	_detail.add_child(tabs)
	var group := ButtonGroup.new()
	var tab_names := ["Top Plays", "Recent Runs", "Achievements", "Hall of Fame"]
	for i in tab_names.size():
		var c := UI.chip(tab_names[i], _tab == i, P.CYAN, 15)
		c.button_group = group
		var idx := i
		c.pressed.connect(func() -> void:
			_tab = idx
			_fill_detail())
		tabs.add_child(c)
	if _tab == 2:
		_fill_achievements(p)
		return
	if _tab == 3:
		_fill_hall_of_fame()
		return
	var rows: Array = ProfileManager.top_plays(p, 15) if _tab == 0 else p["history"]
	if rows.is_empty():
		_detail.add_child(UI.label("No runs yet — go play something!", 16, P.STEEL))
	for i in rows.size():
		_detail.add_child(_run_row(i + 1, rows[i]))


func _fill_achievements(p: Dictionary) -> void:
	var got: Dictionary = p.get("achievements", {})
	_detail.add_child(UI.label("%d / %d unlocked" % [got.size(), ProfileManager.ACHIEVEMENTS.size()], 15, P.STEEL))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	_detail.add_child(grid)
	for id in ProfileManager.ACHIEVEMENTS:
		var a: Array = ProfileManager.ACHIEVEMENTS[id]
		var on := got.has(id)
		var pc := PanelContainer.new()
		pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pc.add_theme_stylebox_override("panel", UI.accent_box(P.GOLD if on else P.STEEL, 0.12 if on else 0.04, 14, 0.7 if on else 0.2))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		pc.add_child(h)
		var ic := UI.icon(a[2], 26, P.GOLD if on else Color(P.STEEL, 0.6))
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(ic)
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", -2)
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		v.add_child(UI.label(a[0], 17, P.ICE if on else P.STEEL))
		var d := UI.label(a[1], 13, P.STEEL)
		d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(d)
		if on:
			v.add_child(UI.label("Unlocked %s" % Time.get_date_string_from_unix_time(int(got[id])), 11, P.GOLD))
		grid.add_child(pc)


func _fill_hall_of_fame() -> void:
	_detail.add_child(UI.label("Every profile on this device, ranked by total PP.", 15, P.STEEL))
	var rows := ProfileManager.hall_of_fame()
	for i in rows.size():
		var r: Dictionary = rows[i]
		var pc := PanelContainer.new()
		var sb := UI.glass_box(12, 0.6, 0.5 if r["is_active"] else 0.12)
		sb.content_margin_top = 8
		sb.content_margin_bottom = 8
		pc.add_theme_stylebox_override("panel", sb)
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 12)
		pc.add_child(h)
		var medal := [P.GOLD, Color("c7cfdd"), Color("cd7f40")]
		var rank := UI.label("#%d" % (i + 1), 20, medal[i] if i < 3 else P.STEEL)
		rank.custom_minimum_size = Vector2(44, 0)
		h.add_child(rank)
		h.add_child(UI.avatar(r["name"], r["badge_color"], 36))
		var nm := UI.label(r["name"], 18, P.ICE)
		nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(nm)
		h.add_child(UI.tier_badge(Rank.tier_info(float(r["total_pp"])), 13))
		h.add_child(UI.label(UI.format_pp(float(r["total_pp"])), 17, P.ICE))
		h.add_child(UI.label("%d plays  ·  %.1f%%  ·  %d achievements" % [r["plays"], float(r["best_accuracy"]) * 100.0, r["achievements"]], 13, P.STEEL))
		_detail.add_child(pc)


func _run_row(n: int, r: Dictionary) -> Control:
	var pc := PanelContainer.new()
	var sb := UI.glass_box(10, 0.5, 0.1)
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	pc.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	pc.add_child(h)
	var num := UI.label("#%d" % n, 15, P.STEEL)
	num.custom_minimum_size = Vector2(36, 0)
	h.add_child(num)
	var g := UI.label(String(r.get("grade", "-")), 20, UI.grade_color(String(r.get("grade", ""))))
	g.custom_minimum_size = Vector2(36, 0)
	h.add_child(g)
	var t := UI.label("%s [%s]" % [r.get("title", r.get("map_id", "")), r.get("version", "")], 16, P.ICE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.clip_text = true
	h.add_child(t)
	h.add_child(UI.label("%.2f%%" % (float(r.get("accuracy", 0.0)) * 100.0), 15, P.ICE))
	var ranked: bool = r.get("ranked", true)
	h.add_child(UI.label("%.0f pp" % float(r.get("pp", 0.0)) if ranked else "casual", 15, P.GOLD if ranked else P.STEEL))
	if r.has("time"):
		h.add_child(UI.label(Time.get_date_string_from_unix_time(int(r["time"])), 13, P.STEEL))
	return pc


func _name_dialog(title: String, initial: String, on_ok: Callable) -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(P.VOID, 0.75)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var cc := CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(480, 0)
	panel.add_theme_stylebox_override("panel", UI.glass_box(20, 0.96, 0.35))
	cc.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	panel.add_child(v)
	v.add_child(UI.label(title, 24, P.ICE))
	var le := LineEdit.new()
	le.text = initial
	le.max_length = 20
	le.placeholder_text = "Profile name"
	le.custom_minimum_size = Vector2(0, 50)
	v.add_child(le)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 10)
	v.add_child(row)
	var cancel := UI.button("Cancel", 17)
	cancel.custom_minimum_size.x = 120
	cancel.pressed.connect(root.queue_free)
	row.add_child(cancel)
	var ok := UI.button("Save", 17, P.CYAN)
	ok.custom_minimum_size.x = 120
	var submit := func() -> void:
		root.queue_free()
		on_ok.call(le.text)
	ok.pressed.connect(submit)
	le.text_submitted.connect(func(_t: String) -> void: submit.call())
	row.add_child(ok)
	add_child(root)
	le.grab_focus.call_deferred()
