extends RefCounted
class_name UIModals

## ==============================================================================
## VINADI — SHARED MODAL SYSTEM (SCOREBOARD & CREDITS)
## Stark, minimalist industrial black & white design for Itch.io releases.
## High contrast, crisp borders, no neon.
## ==============================================================================

static func get_font() -> FontFile:
	var path: String = "res://fonts/Rajdhani-SemiBold.ttf"
	if ResourceLoader.exists(path):
		return load(path) as FontFile
	return null


# ── Scoreboard Modal ──────────────────────────────────────────────────────────

static func build_scoreboard_modal(parent: Node, on_close_callback: Callable = Callable()) -> Control:
	var font := get_font()
	var overlay := Control.new()
	overlay.name = "ScoreboardModal"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false

	# Dark backdrop
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.90)
	overlay.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(740, 520)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.03, 0.98)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(1.0, 1.0, 1.0, 0.9)
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_right = 2
	sb.corner_radius_bottom_left = 2
	sb.content_margin_left = 32
	sb.content_margin_right = 32
	sb.content_margin_top = 28
	sb.content_margin_bottom = 24
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	panel.add_child(vbox)

	# Title
	var title := Label.new()
	title.text = "FACILITY EVACUATION RECORDS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color.WHITE)
	if font: title.add_theme_font_override("font", font)
	vbox.add_child(title)

	var subtitle := Label.new()
	subtitle.name = "ScoreSubtitle"
	subtitle.text = "ONLINE GLOBAL DIVISION" if ScoreManager.is_online_configured() else "LOCAL RECORD ARCHIVE (ITCH.IO)"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.add_theme_font_size_override("font_size", 13)
	subtitle.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6, 1.0))
	if font: subtitle.add_theme_font_override("font", font)
	vbox.add_child(subtitle)

	# Divider line
	var sep := ColorRect.new()
	sep.custom_minimum_size.y = 1
	sep.color = Color(1.0, 1.0, 1.0, 0.25)
	vbox.add_child(sep)

	# Table Header
	var header_hbox := HBoxContainer.new()
	header_hbox.add_theme_constant_override("separation", 16)
	vbox.add_child(header_hbox)

	var col_rank := Label.new(); col_rank.text = "RANK"; col_rank.custom_minimum_size.x = 60
	var col_name := Label.new(); col_name.text = "TAG"; col_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var col_time := Label.new(); col_time.text = "TIME"; col_time.custom_minimum_size.x = 110
	var col_status := Label.new(); col_status.text = "STATUS"; col_status.custom_minimum_size.x = 140

	for lbl in [col_rank, col_name, col_time, col_status]:
		lbl.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65, 1.0))
		lbl.add_theme_font_size_override("font_size", 15)
		if font: lbl.add_theme_font_override("font", font)
		header_hbox.add_child(lbl)

	# Scroll list of entries
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var list_vbox := VBoxContainer.new()
	list_vbox.name = "RecordList"
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(list_vbox)

	# Close button
	var close_btn := create_sci_fi_button("CLOSE", Vector2(180, 42), font)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(func():
		overlay.visible = false
		if on_close_callback.is_valid():
			on_close_callback.call()
	)
	vbox.add_child(close_btn)

	parent.add_child(overlay)
	refresh_scoreboard_data(overlay)

	# Auto-refresh whenever scores update (local or online)
	var on_update: Callable = func():
		if is_instance_valid(overlay) and overlay.visible:
			refresh_scoreboard_data(overlay)
	ScoreManager.scores_updated.connect(on_update)
	overlay.tree_exiting.connect(func():
		if ScoreManager.scores_updated.is_connected(on_update):
			ScoreManager.scores_updated.disconnect(on_update)
	)

	return overlay


static func refresh_scoreboard_data(overlay: Control) -> void:
	var font := get_font()

	var sub := overlay.find_child("ScoreSubtitle", true, false) as Label
	if sub:
		sub.text = "ONLINE GLOBAL DIVISION" if ScoreManager.is_online_configured() else "LOCAL RECORD ARCHIVE (ITCH.IO)"
		sub.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6, 1.0))

	var list_vbox := overlay.find_child("RecordList", true, false)
	if not list_vbox:
		return

	for child in list_vbox.get_children():
		child.queue_free()

	# Query online backend if configured
	if ScoreManager.is_online_configured():
		ScoreManager.fetch_online_scores()

	var scores: Array[Dictionary] = ScoreManager.get_scores()
	var current_player: String = ScoreManager.get_player_name()

	if scores.is_empty():
		var empty_box := VBoxContainer.new()
		empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
		empty_box.add_theme_constant_override("separation", 8)

		var empty_lbl := Label.new()
		empty_lbl.text = "NO EVACUATION RECORDS LOGGED"
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.add_theme_font_size_override("font_size", 18)
		empty_lbl.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9, 1.0))
		if font: empty_lbl.add_theme_font_override("font", font)
		empty_box.add_child(empty_lbl)

		var hint_lbl := Label.new()
		hint_lbl.text = "ENTER YOUR 3-LETTER TAG ON THE MAIN MENU AND EVACUATE TO SET A TIME."
		hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint_lbl.add_theme_font_size_override("font_size", 14)
		hint_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6, 1.0))
		if font: hint_lbl.add_theme_font_override("font", font)
		empty_box.add_child(hint_lbl)

		list_vbox.add_child(empty_box)
		return

	var rank_idx: int = 1
	for entry in scores:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)

		var e_name: String = str(entry.get("name", "UNKNOWN"))
		var e_time: float = float(entry.get("time_seconds", 0.0))
		var e_status: String = str(entry.get("status", "DECONTAMINATED"))
		var is_current: bool = (e_name == current_player)

		var text_color: Color = Color.WHITE if is_current else Color(0.85, 0.85, 0.85, 1.0)

		var r_lbl := Label.new()
		r_lbl.text = "#%d" % rank_idx
		r_lbl.custom_minimum_size.x = 60
		r_lbl.add_theme_color_override("font_color", text_color)
		r_lbl.add_theme_font_size_override("font_size", 16)
		if font: r_lbl.add_theme_font_override("font", font)
		row.add_child(r_lbl)

		var n_lbl := Label.new()
		n_lbl.text = e_name + (" [YOU]" if is_current else "")
		n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n_lbl.add_theme_color_override("font_color", text_color)
		n_lbl.add_theme_font_size_override("font_size", 16)
		if font: n_lbl.add_theme_font_override("font", font)
		row.add_child(n_lbl)

		var t_lbl := Label.new()
		t_lbl.text = "%0.2fs" % e_time
		t_lbl.custom_minimum_size.x = 110
		t_lbl.add_theme_color_override("font_color", text_color)
		t_lbl.add_theme_font_size_override("font_size", 16)
		if font: t_lbl.add_theme_font_override("font", font)
		row.add_child(t_lbl)

		var s_lbl := Label.new()
		s_lbl.text = e_status
		s_lbl.custom_minimum_size.x = 140
		s_lbl.add_theme_color_override("font_color", Color.WHITE if e_status == "DECONTAMINATED" else Color(0.55, 0.55, 0.55, 1.0))
		s_lbl.add_theme_font_size_override("font_size", 14)
		if font: s_lbl.add_theme_font_override("font", font)
		row.add_child(s_lbl)

		list_vbox.add_child(row)
		rank_idx += 1


# ── Credits Modal ─────────────────────────────────────────────────────────────

static func build_credits_modal(parent: Node, on_close_callback: Callable = Callable()) -> Control:
	var font := get_font()
	var overlay := Control.new()
	overlay.name = "CreditsModal"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false

	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.0, 0.0, 0.0, 0.90)
	overlay.add_child(backdrop)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(740, 560)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.03, 0.03, 0.98)
	sb.border_width_left = 2
	sb.border_width_top = 2
	sb.border_width_right = 2
	sb.border_width_bottom = 2
	sb.border_color = Color(1.0, 1.0, 1.0, 0.9)
	sb.corner_radius_top_left = 2
	sb.corner_radius_top_right = 2
	sb.corner_radius_bottom_right = 2
	sb.corner_radius_bottom_left = 2
	sb.content_margin_left = 36
	sb.content_margin_right = 36
	sb.content_margin_top = 30
	sb.content_margin_bottom = 26
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	panel.add_child(vbox)

	# Header
	var title := Label.new()
	title.text = "CREDITS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", Color.WHITE)
	if font: title.add_theme_font_override("font", font)
	vbox.add_child(title)

	var sep := ColorRect.new()
	sep.custom_minimum_size.y = 1
	sep.color = Color(1.0, 1.0, 1.0, 0.25)
	vbox.add_child(sep)

	# Content scroll
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	var cred_vbox := VBoxContainer.new()
	cred_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cred_vbox.add_theme_constant_override("separation", 18)
	scroll.add_child(cred_vbox)

	# GAME DESIGN, ART & DEVELOPMENT
	_add_credit_section(cred_vbox, font, "GAME DESIGN, ART & DEVELOPMENT", "dreadcomrade")

	# MUSIC
	_add_credit_section(cred_vbox, font, "MUSIC", "Can Ünal (Redastic)\nMain Menu Theme\nVINADI Theme")

	# ENGINE
	_add_credit_section(cred_vbox, font, "ENGINE", "Godot Engine, © Godot Engine contributors (MIT License)")

	# SPECIAL THANKS (Player Tribute)
	var player_box := VBoxContainer.new()
	player_box.name = "PlayerCreditBox"
	player_box.add_theme_constant_override("separation", 4)
	cred_vbox.add_child(player_box)
	refresh_credits_player_box(player_box, font)

	# Studio Signature
	var studio_lbl := Label.new()
	studio_lbl.text = "Dread Comrade Studios"
	studio_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	studio_lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 1.0))
	studio_lbl.add_theme_font_size_override("font_size", 16)
	if font: studio_lbl.add_theme_font_override("font", font)
	cred_vbox.add_child(studio_lbl)

	# Close button
	var close_btn := create_sci_fi_button("CLOSE", Vector2(180, 42), font)
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	close_btn.pressed.connect(func():
		overlay.visible = false
		if on_close_callback.is_valid():
			on_close_callback.call()
	)
	vbox.add_child(close_btn)

	parent.add_child(overlay)
	return overlay


static func _add_credit_section(parent: VBoxContainer, font: FontFile, category: String, names: String) -> void:
	var cat_lbl := Label.new()
	cat_lbl.text = category
	cat_lbl.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65, 1.0))
	cat_lbl.add_theme_font_size_override("font_size", 14)
	if font: cat_lbl.add_theme_font_override("font", font)
	parent.add_child(cat_lbl)

	var name_lbl := Label.new()
	name_lbl.text = names
	name_lbl.add_theme_color_override("font_color", Color.WHITE)
	name_lbl.add_theme_font_size_override("font_size", 18)
	if font: name_lbl.add_theme_font_override("font", font)
	parent.add_child(name_lbl)


static func refresh_credits_player(overlay: Control) -> void:
	var font := get_font()
	var player_box := overlay.find_child("PlayerCreditBox", true, false) as VBoxContainer
	if player_box:
		refresh_credits_player_box(player_box, font)


static func refresh_credits_player_box(player_box: VBoxContainer, font: FontFile) -> void:
	for child in player_box.get_children():
		child.queue_free()

	# Only show the player tribute in credits if they have beaten the game and been decontaminated
	if not ScoreManager.has_won:
		return

	var p_name: String = ScoreManager.get_player_name().strip_edges()
	if p_name.is_empty():
		p_name = "OPERATIVE"

	var cat_lbl := Label.new()
	cat_lbl.text = "SPECIAL THANKS"
	cat_lbl.add_theme_color_override("font_color", Color(0.65, 0.65, 0.65, 1.0))
	cat_lbl.add_theme_font_size_override("font_size", 14)
	if font: cat_lbl.add_theme_font_override("font", font)
	player_box.add_child(cat_lbl)

	var tribute_lbl := Label.new()
	tribute_lbl.text = "Operative: %s, for braving airborne contamination and executing emergency evacuation protocols" % p_name
	tribute_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	tribute_lbl.add_theme_color_override("font_color", Color.WHITE)
	tribute_lbl.add_theme_font_size_override("font_size", 16)
	if font: tribute_lbl.add_theme_font_override("font", font)
	player_box.add_child(tribute_lbl)


# ── Shared Button Builder (Monochrome / Stark Industrial) ─────────────────────

static func create_sci_fi_button(text_str: String, min_size: Vector2, font: FontFile) -> Button:
	var btn := Button.new()
	btn.text = text_str
	btn.custom_minimum_size = min_size
	btn.add_theme_font_size_override("font_size", 18)
	if font:
		btn.add_theme_font_override("font", font)

	# Normal style: Stark black with crisp white border
	var normal_sb := StyleBoxFlat.new()
	normal_sb.bg_color = Color(0, 0, 0, 1)
	normal_sb.border_width_left = 2
	normal_sb.border_width_top = 2
	normal_sb.border_width_right = 2
	normal_sb.border_width_bottom = 2
	normal_sb.border_color = Color(1, 1, 1, 0.9)
	normal_sb.corner_radius_top_left = 2
	normal_sb.corner_radius_top_right = 2
	normal_sb.corner_radius_bottom_right = 2
	normal_sb.corner_radius_bottom_left = 2
	normal_sb.content_margin_left = 16
	normal_sb.content_margin_right = 16
	normal_sb.content_margin_top = 8
	normal_sb.content_margin_bottom = 8
	btn.add_theme_stylebox_override("normal", normal_sb)

	# Hover style: Charcoal gray with bright white border
	var hover_sb := StyleBoxFlat.new()
	hover_sb.bg_color = Color(0.14, 0.14, 0.14, 1)
	hover_sb.border_width_left = 2
	hover_sb.border_width_top = 2
	hover_sb.border_width_right = 2
	hover_sb.border_width_bottom = 2
	hover_sb.border_color = Color(1, 1, 1, 1)
	hover_sb.corner_radius_top_left = 2
	hover_sb.corner_radius_top_right = 2
	hover_sb.corner_radius_bottom_right = 2
	hover_sb.corner_radius_bottom_left = 2
	hover_sb.content_margin_left = 16
	hover_sb.content_margin_right = 16
	hover_sb.content_margin_top = 8
	hover_sb.content_margin_bottom = 8
	btn.add_theme_stylebox_override("hover", hover_sb)

	# Pressed style: Mid gray with white border
	var pressed_sb := StyleBoxFlat.new()
	pressed_sb.bg_color = Color(0.24, 0.24, 0.24, 1)
	pressed_sb.border_width_left = 2
	pressed_sb.border_width_top = 2
	pressed_sb.border_width_right = 2
	pressed_sb.border_width_bottom = 2
	pressed_sb.border_color = Color(1, 1, 1, 1)
	pressed_sb.corner_radius_top_left = 2
	pressed_sb.corner_radius_top_right = 2
	pressed_sb.corner_radius_bottom_right = 2
	pressed_sb.corner_radius_bottom_left = 2
	btn.add_theme_stylebox_override("pressed", pressed_sb)

	# Focus style: Draw center false, clean white border
	var focus_sb := StyleBoxFlat.new()
	focus_sb.draw_center = false
	focus_sb.border_width_left = 2
	focus_sb.border_width_top = 2
	focus_sb.border_width_right = 2
	focus_sb.border_width_bottom = 2
	focus_sb.border_color = Color(1, 1, 1, 0.8)
	focus_sb.corner_radius_top_left = 2
	focus_sb.corner_radius_top_right = 2
	focus_sb.corner_radius_bottom_right = 2
	focus_sb.corner_radius_bottom_left = 2
	btn.add_theme_stylebox_override("focus", focus_sb)

	btn.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	btn.add_theme_color_override("font_pressed_color", Color(0.85, 0.85, 0.85))

	return btn
