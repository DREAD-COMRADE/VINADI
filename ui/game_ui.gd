extends CanvasLayer

const UIModals = preload("res://ui/ui_modals.gd")
const TouchHelper = preload("res://core/touch_helper.gd")
const MobileControlsScene = preload("res://ui/mobile_controls.tscn")

# ==============================================================================
# VINADI — GAMEPLAY CONTROLLER & EVENT COORDINATOR
# Drives 20s countdown, level win/loss screens, pause menu, interact prompts, and HUD.
# ==============================================================================

signal player_won
signal player_lost

@export var total_time: float = 20.0
@export var disable_timer: bool = false

var time_remaining: float
var is_running: bool = false
var game_ended: bool = false
var freeze_timer: bool = false
var is_paused: bool = false
var _elapsed_time: float = 0.0

# References
var _hud: VINADI_UI = null
var _cached_player: CharacterBody3D = null
var _interact_prompt: Label
var _mobile_controls: Control = null
var _win_screen: Control
var _game_over_screen: Control
var _pause_screen: Control
var _win_subtitle_lbl: Label = null
var _win_stats_lbl: Label = null
var _credits_modal: Control = null


var _bg_music_player: AudioStreamPlayer = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().quit_on_go_back = false
	add_to_group("game_ui")
	layer = 6
	time_remaining = total_time
	_create_entry_fade_curtain()
	call_deferred("_setup_hud")
	call_deferred("_setup_music")
	_build_popups()
	is_running = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _credits_modal and _credits_modal.visible:
			_credits_modal.visible = false
		elif not game_ended:
			toggle_pause()


func _create_entry_fade_curtain() -> void:
	var curtain := ColorRect.new()
	curtain.name = "EntryFadeCurtain"
	curtain.color = Color(0, 0, 0, 1)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(curtain)

	# 2-frame hold as a final safety net while the scene tree finishes
	# setting up. The heavy shader/lightmap warmup runs in loading_screen.gd.
	await get_tree().process_frame
	await get_tree().process_frame

	var tw := create_tween()
	tw.tween_property(curtain, "color:a", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(curtain.queue_free)


func _setup_music() -> void:
	# -- Priority order for in-game music (add your final track as ver2.ogg; fallbacks kept) --
	const INGAME_MUSIC_PATHS: Array[String] = [
		"res://assets/audio/ver2.ogg",
		"res://assets/audio/VINADI_theme.ogg",
		"res://assets/audio/VINADI_theme.wav",
		"res://assets/VINADI_theme.ogg",
		"res://assets/VINADI_theme.wav",
	]

	# If the loading screen already placed a player node, reuse it.
	var existing: AudioStreamPlayer = get_node_or_null("InGameMusicPlayer") as AudioStreamPlayer
	if not existing and get_parent():
		existing = get_parent().get_node_or_null("InGameMusicPlayer") as AudioStreamPlayer

	if not existing:
		# Find the first available track
		var music_stream: AudioStream = null
		for path in INGAME_MUSIC_PATHS:
			if ResourceLoader.exists(path):
				music_stream = load(path) as AudioStream
				if music_stream:
					break

		if music_stream:
			_bg_music_player = AudioStreamPlayer.new()
			_bg_music_player.name = "InGameMusicPlayer"
			_bg_music_player.stream = music_stream
			_bg_music_player.volume_db = -4.0
			_bg_music_player.process_mode = Node.PROCESS_MODE_ALWAYS
			add_child(_bg_music_player)
			_bg_music_player.finished.connect(func():
				if is_instance_valid(_bg_music_player):
					_bg_music_player.play()
			)
			_bg_music_player.play()
	else:
		_bg_music_player = existing
		# Swap to the preferred track if the player has a different stream
		for path in INGAME_MUSIC_PATHS:
			if ResourceLoader.exists(path):
				var preferred: AudioStream = load(path) as AudioStream
				if preferred and _bg_music_player.stream != preferred:
					_bg_music_player.stream = preferred
					_bg_music_player.seek(0.0)
				break
		if not _bg_music_player.playing:
			_bg_music_player.play()
		_bg_music_player.finished.connect(func():
			if is_instance_valid(_bg_music_player):
				_bg_music_player.play()
		)


func _setup_hud() -> void:
	var huds := get_tree().get_nodes_in_group("hud")
	if huds.size() > 0:
		_hud = huds[0] as VINADI_UI
	if _hud:
		_hud.set_countdown(time_remaining, total_time)
		# Use a wrapper so mask depletion doesn't override a simultaneous chamber win
		if not _hud.contamination_depleted.is_connected(_on_contamination_depleted):
			_hud.contamination_depleted.connect(_on_contamination_depleted)
		_sync_gas_mask_hud()
		_sync_boost_hud()


## Called when the gas mask integrity hits 0.
## Player gets CONTAMINATED only if NOT already inside the decon chamber.
func _on_contamination_depleted() -> void:
	if game_ended:
		return

	var decon := get_tree().get_nodes_in_group("decon_chamber")

	# Grace check 1: chamber already fired _activate (door sealed, player inside)
	for d in decon:
		if d.get("_activated"):
			return

	# Grace check 2: player is inside the chamber AABB right now
	for d in decon:
		if d.has_method("is_player_inside") and d.is_player_inside():
			if d.has_method("force_decontaminate"):
				d.force_decontaminate()
				return

	# Grace check 3: loose proximity — 1.5 m margin around the AABB in case of edge-standing
	var player := _get_player()
	if player:
		var ppos := player.global_position
		for d in decon:
			var cmin = d.get("CHAMBER_MIN")
			var cmax = d.get("CHAMBER_MAX")
			if cmin != null and cmax != null:
				var margin := 1.5
				if ppos.x >= cmin.x - margin and ppos.x <= cmax.x + margin and \
						ppos.z >= cmin.z - margin and ppos.z <= cmax.z + margin:
					if d.has_method("force_decontaminate"):
						d.force_decontaminate()
						return

	trigger_game_over()


func _get_player() -> CharacterBody3D:
	if not is_instance_valid(_cached_player):
		_cached_player = get_tree().get_first_node_in_group(&"player") as CharacterBody3D
	return _cached_player


## Keep the HUD integrity readout tied to the player's actual gas-mask durability.
## Uses cached player reference to eliminate per-frame Array allocations and tree queries.
func _sync_gas_mask_hud() -> void:
	if not is_instance_valid(_hud):
		return

	var player := _get_player()
	if not player:
		return

	var durability: float = -1.0
	if player.has_method("get_gas_mask_durability"):
		durability = float(player.call("get_gas_mask_durability"))
	elif "gas_mask_durability" in player:
		durability = float(player.get("gas_mask_durability"))

	if durability >= 0.0:
		_hud.set_contamination(clampf(durability, 0.0, 100.0))


func _sync_boost_hud() -> void:
	if not is_instance_valid(_hud):
		return

	var player := _get_player()
	if not player:
		return

	var energy: float = float(player.call("get_boost_energy")) if player.has_method("get_boost_energy") else 100.0
	var max_energy: float = float(player.call("get_boost_max_energy")) if player.has_method("get_boost_max_energy") else 100.0
	var is_active: bool = bool(player.call("is_boost_active")) if player.has_method("is_boost_active") else false
	var can_boost: bool = bool(player.call("can_activate_boost")) if player.has_method("can_activate_boost") else true
	var cooldown: float = float(player.call("get_boost_cooldown")) if player.has_method("get_boost_cooldown") else 0.0

	if _hud.has_method("set_boost"):
		_hud.call("set_boost", energy, max_energy, is_active, can_boost, cooldown)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if not game_ended:
			toggle_pause()
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not is_running or game_ended or is_paused:
		return

	_elapsed_time += delta

	if not disable_timer and not freeze_timer:
		time_remaining = max(0.0, time_remaining - delta)
	else:
		time_remaining = total_time

	if _hud:
		if disable_timer:
			if _hud.timer_digits:
				_hud.timer_digits.text = "FREE ROAM"
			if _hud.timer_bar:
				_hud.timer_bar.max_value = total_time
				_hud.timer_bar.value = total_time
		else:
			_hud.set_countdown(time_remaining, total_time)
		_sync_gas_mask_hud()
		_sync_boost_hud()

	if not disable_timer and time_remaining <= 0.0:
		# Safety check: if player is safely inside decontamination chamber, complete win!
		var decon := get_tree().get_nodes_in_group("decon_chamber")
		for d in decon:
			if d.has_method("is_player_inside") and d.is_player_inside():
				if d.has_method("force_decontaminate"):
					d.force_decontaminate()
					return
		trigger_game_over()


# ==============================================================================
# PUBLIC API (Win / Lose / Reset / Interaction / Pause)
# ==============================================================================

func toggle_pause(force_state = null) -> void:
	if game_ended:
		return

	if force_state != null:
		is_paused = bool(force_state)
	else:
		is_paused = not is_paused

	get_tree().paused = is_paused
	_set_all_music_paused(is_paused)

	if _pause_screen:
		_pause_screen.visible = is_paused

	if is_paused:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if TouchHelper.is_touch_active() else Input.MOUSE_MODE_CAPTURED


func trigger_win() -> void:
	if game_ended:
		return
	if is_paused:
		toggle_pause(false)
	game_ended = true
	is_running = false

	var sm = get_node_or_null("/root/ScoreManager")
	if sm and sm.has_method("mark_game_won"):
		sm.mark_game_won()

	var players := get_tree().get_nodes_in_group("player")
	for p in players:
		if p.has_method("disable_controls"):
			p.disable_controls()
	# Fade in-game music down when win screen appears
	if is_instance_valid(_bg_music_player) and _bg_music_player.playing:
		var tw := create_tween()
		tw.tween_property(_bg_music_player, "volume_db", -80.0, 1.2)
		tw.tween_callback(_bg_music_player.stop)

	# Calculate evacuation time
	var time_taken: float = maxf(0.01, _elapsed_time if disable_timer else (total_time - time_remaining))
	var score_res: Dictionary = {}
	if sm and sm.has_method("save_score"):
		score_res = sm.save_score(time_taken, "DECONTAMINATED")

	if _win_subtitle_lbl:
		_win_subtitle_lbl.text = "DOOR SEALED IN %0.2f SECONDS" % time_taken
		_win_subtitle_lbl.visible = true

	if _win_screen:
		_win_screen.visible = true
	if _interact_prompt:
		_interact_prompt.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	emit_signal("player_won")


func trigger_game_over() -> void:
	if game_ended:
		return
	if is_paused:
		toggle_pause(false)
	game_ended = true
	is_running = false
	var players := get_tree().get_nodes_in_group("player")
	for p in players:
		if p.has_method("disable_controls"):
			p.disable_controls()
	# Fade in-game music down when game over screen appears
	if is_instance_valid(_bg_music_player) and _bg_music_player.playing:
		var tw := create_tween()
		tw.tween_property(_bg_music_player, "volume_db", -80.0, 1.2)
		tw.tween_callback(_bg_music_player.stop)
	if _game_over_screen:
		_game_over_screen.visible = true
	if _interact_prompt:
		_interact_prompt.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	emit_signal("player_lost")


func show_interact_prompt(visible_state: bool, prompt_text: String = "") -> void:
	if _interact_prompt:
		if prompt_text != "":
			_interact_prompt.text = prompt_text
		_interact_prompt.visible = visible_state and not game_ended and not is_paused


func reset_game() -> void:
	if is_paused:
		toggle_pause(false)
	time_remaining = total_time
	game_ended = false
	is_running = true
	freeze_timer = false
	var players := get_tree().get_nodes_in_group("player")
	for p in players:
		if p.has_method("enable_controls"):
			p.enable_controls()
	if _win_screen:
		_win_screen.visible = false
	if _game_over_screen:
		_game_over_screen.visible = false
	if _interact_prompt:
		_interact_prompt.visible = false
	if _hud:
		_hud.set_countdown(total_time, total_time)
		_sync_gas_mask_hud()
		_sync_boost_hud()
	for d in get_tree().get_nodes_in_group("chamber_door"):
		if d.has_method("reset_door"):
			d.reset_door()
	for c in get_tree().get_nodes_in_group("decon_chamber"):
		if c.has_method("reset_chamber"):
			c.reset_chamber()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if TouchHelper.is_touch_active() else Input.MOUSE_MODE_CAPTURED


# ==============================================================================
# POPUPS & INTERACTION PROMPT CONSTRUCTION
# ==============================================================================

func _build_popups() -> void:
	var font: FontFile = _load_font()

	var root: Control = Control.new()
	root.name = "PopupRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Mobile / Touch FPS Controls (auto-shows on Android, iOS, Mobile Web, and Touchscreens)
	if MobileControlsScene:
		_mobile_controls = MobileControlsScene.instantiate()
		if _mobile_controls.has_method("setup"):
			_mobile_controls.call("setup", self)
		root.add_child(_mobile_controls)

	# Interaction prompt: [ E ] / CLICK  DECONTAMINATE
	_interact_prompt = Label.new()
	_interact_prompt.name = "InteractPrompt"
	_interact_prompt.text = "[ E ]  or  CLICK   DECONTAMINATE"
	_interact_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_prompt.add_theme_font_size_override("font_size", 24)
	_interact_prompt.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 1.0))
	_interact_prompt.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_interact_prompt.add_theme_constant_override("shadow_offset_x", 1)
	_interact_prompt.add_theme_constant_override("shadow_offset_y", 1)
	if font:
		_interact_prompt.add_theme_font_override("font", font)
	_interact_prompt.set_anchor_and_offset(SIDE_LEFT, 0.5, -280.0)
	_interact_prompt.set_anchor_and_offset(SIDE_RIGHT, 0.5, 280.0)
	_interact_prompt.set_anchor_and_offset(SIDE_TOP, 1.0, -118.0)
	_interact_prompt.set_anchor_and_offset(SIDE_BOTTOM, 1.0, -72.0)
	_interact_prompt.visible = false
	root.add_child(_interact_prompt)

	# Pause screen
	_pause_screen = _build_pause_screen(root, font)

	# Win & Game Over screens (DECONTAMINATED = Green, CONTAMINATED = Red)
	_win_screen = _build_end_screen(
		root, font,
		"DECONTAMINATED",
		"",
		Color(0.12, 1.0, 0.45),
		Color(0.01, 0.05, 0.02, 0.94),
		"PLAY AGAIN"
	)
	_game_over_screen = _build_end_screen(
		root, font,
		"CONTAMINATED",
		"",
		Color(1.0, 0.22, 0.22),
		Color(0.06, 0.01, 0.01, 0.94),
		"TRY AGAIN"
	)


func _build_pause_screen(parent: Control, font: FontFile) -> Control:
	var overlay: Control = Control.new()
	overlay.name = "PauseOverlay"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false

	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.02, 0.02, 0.92)
	overlay.add_child(backdrop)

	var center_container: CenterContainer = CenterContainer.new()
	center_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center_container)

	var content_box: VBoxContainer = VBoxContainer.new()
	content_box.alignment = BoxContainer.ALIGNMENT_CENTER
	content_box.add_theme_constant_override("separation", 24)
	center_container.add_child(content_box)

	var title_lbl: Label = Label.new()
	title_lbl.text = "PAUSED"
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 64)
	title_lbl.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0))
	title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	title_lbl.add_theme_constant_override("shadow_offset_x", 2)
	title_lbl.add_theme_constant_override("shadow_offset_y", 2)
	if font:
		title_lbl.add_theme_font_override("font", font)
	content_box.add_child(title_lbl)

	var sub_lbl: Label = Label.new()
	sub_lbl.text = "MISSION SUSPENDED"
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override("font_size", 18)
	sub_lbl.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	if font:
		sub_lbl.add_theme_font_override("font", font)
	content_box.add_child(sub_lbl)

	var btn_vbox: VBoxContainer = VBoxContainer.new()
	btn_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_vbox.add_theme_constant_override("separation", 14)
	content_box.add_child(btn_vbox)

	var resume_btn := _create_sci_fi_button("RESUME", Vector2(250, 52), font)
	resume_btn.pressed.connect(func():
		toggle_pause(false)
	)
	btn_vbox.add_child(resume_btn)

	var restart_btn := _create_sci_fi_button("RESTART", Vector2(250, 52), font)
	restart_btn.pressed.connect(func():
		_set_all_music_paused(false)
		get_tree().paused = false
		Engine.time_scale = 1.0
		get_tree().reload_current_scene()
	)
	btn_vbox.add_child(restart_btn)

	var menu_btn := _create_sci_fi_button("MAIN MENU", Vector2(250, 52), font)
	menu_btn.pressed.connect(func():
		_set_all_music_paused(false)
		get_tree().paused = false
		Engine.time_scale = 1.0
		get_tree().change_scene_to_file("res://ui/main_menu.tscn")
	)
	btn_vbox.add_child(menu_btn)

	parent.add_child(overlay)
	return overlay


func _set_all_music_paused(paused_state: bool) -> void:
	if is_instance_valid(_bg_music_player):
		_bg_music_player.stream_paused = paused_state
	if get_tree() and get_tree().root:
		for p in get_tree().root.find_children("*", "AudioStreamPlayer", true, false):
			p.stream_paused = paused_state
		for p3 in get_tree().root.find_children("*", "AudioStreamPlayer3D", true, false):
			p3.stream_paused = paused_state


func _build_end_screen(
		parent: Control,
		font: FontFile,
		title: String,
		subtitle: String,
		accent: Color,
		bg: Color,
		btn_text: String
	) -> Control:

	var overlay: Control = Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.visible = false

	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = bg
	overlay.add_child(backdrop)

	var center_container: CenterContainer = CenterContainer.new()
	center_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center_container)

	var content_box: VBoxContainer = VBoxContainer.new()
	content_box.alignment = BoxContainer.ALIGNMENT_CENTER
	content_box.add_theme_constant_override("separation", 22)
	center_container.add_child(content_box)

	var title_lbl: Label = Label.new()
	title_lbl.text = title
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 68)
	title_lbl.add_theme_color_override("font_color", accent)
	title_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	title_lbl.add_theme_constant_override("shadow_offset_x", 2)
	title_lbl.add_theme_constant_override("shadow_offset_y", 2)
	if font:
		title_lbl.add_theme_font_override("font", font)
	content_box.add_child(title_lbl)

	var sub_lbl: Label = Label.new()
	sub_lbl.text = subtitle
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override("font_size", 20)
	sub_lbl.add_theme_color_override("font_color", Color(0.75, 0.75, 0.75))
	if font:
		sub_lbl.add_theme_font_override("font", font)
	sub_lbl.visible = (subtitle != "")
	content_box.add_child(sub_lbl)

	var is_win_screen: bool = (title == "DECONTAMINATED")
	if is_win_screen:
		_win_subtitle_lbl = sub_lbl

	# Button row: Retry + Credits (win only) + Main Menu
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	content_box.add_child(btn_row)

	var retry_btn: Button = _create_sci_fi_button(btn_text, Vector2(170, 48), font)
	retry_btn.pressed.connect(func():
		Engine.time_scale = 1.0
		get_tree().paused = false
		get_tree().reload_current_scene()
	)
	btn_row.add_child(retry_btn)

	if is_win_screen:
		var cred_btn: Button = _create_sci_fi_button("CREDITS", Vector2(170, 48), font)
		cred_btn.pressed.connect(_show_credits)
		btn_row.add_child(cred_btn)

	var menu_btn: Button = _create_sci_fi_button("MAIN MENU", Vector2(170, 48), font)
	menu_btn.pressed.connect(func():
		Engine.time_scale = 1.0
		get_tree().paused = false
		get_tree().change_scene_to_file("res://ui/main_menu.tscn")
	)
	btn_row.add_child(menu_btn)

	parent.add_child(overlay)
	return overlay


func _show_credits() -> void:
	if not _credits_modal:
		_credits_modal = UIModals.build_credits_modal(self)
	else:
		UIModals.refresh_credits_player(_credits_modal)
	_credits_modal.visible = true


func _create_sci_fi_button(text_str: String, min_size: Vector2, font: FontFile) -> Button:
	var btn := Button.new()
	btn.text = text_str
	btn.custom_minimum_size = min_size
	btn.add_theme_font_size_override("font_size", 20)
	if font:
		btn.add_theme_font_override("font", font)

	# Normal style: Black button with crisp white border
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
	normal_sb.content_margin_left = 18
	normal_sb.content_margin_right = 18
	normal_sb.content_margin_top = 10
	normal_sb.content_margin_bottom = 10
	btn.add_theme_stylebox_override("normal", normal_sb)

	# Hover style: Dark charcoal with solid white border, no blue
	var hover_sb := StyleBoxFlat.new()
	hover_sb.bg_color = Color(0.12, 0.12, 0.12, 1)
	hover_sb.border_width_left = 2
	hover_sb.border_width_top = 2
	hover_sb.border_width_right = 2
	hover_sb.border_width_bottom = 2
	hover_sb.border_color = Color(1, 1, 1, 1)
	hover_sb.corner_radius_top_left = 2
	hover_sb.corner_radius_top_right = 2
	hover_sb.corner_radius_bottom_right = 2
	hover_sb.corner_radius_bottom_left = 2
	hover_sb.content_margin_left = 18
	hover_sb.content_margin_right = 18
	hover_sb.content_margin_top = 10
	hover_sb.content_margin_bottom = 10
	btn.add_theme_stylebox_override("hover", hover_sb)

	# Pressed style: Slightly lighter gray with white border
	var pressed_sb := StyleBoxFlat.new()
	pressed_sb.bg_color = Color(0.2, 0.2, 0.2, 1)
	pressed_sb.border_width_left = 2
	pressed_sb.border_width_top = 2
	pressed_sb.border_width_right = 2
	pressed_sb.border_width_bottom = 2
	pressed_sb.border_color = Color(1, 1, 1, 1)
	pressed_sb.corner_radius_top_left = 2
	pressed_sb.corner_radius_top_right = 2
	pressed_sb.corner_radius_bottom_right = 2
	pressed_sb.corner_radius_bottom_left = 2
	pressed_sb.content_margin_left = 18
	pressed_sb.content_margin_right = 18
	pressed_sb.content_margin_top = 10
	pressed_sb.content_margin_bottom = 10
	btn.add_theme_stylebox_override("pressed", pressed_sb)

	# Focus style: Crisp white border, no blue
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
	btn.add_theme_color_override("font_pressed_color", Color(0.9, 0.9, 0.9, 1))
	btn.add_theme_color_override("font_focus_color", Color(1, 1, 1, 1))

	return btn


func _load_font() -> FontFile:
	var path: String = "res://fonts/Rajdhani-SemiBold.ttf"
	if ResourceLoader.exists(path):
		return load(path) as FontFile
	return null
