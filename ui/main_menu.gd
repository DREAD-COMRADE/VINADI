extends Control

const UIModals = preload("res://ui/ui_modals.gd")
const TouchHelper = preload("res://core/touch_helper.gd")

## ==============================================================================
## VINADI — MAIN MENU CONTROLLER
## Displays title, backdrop, gas mask emblem, and sci-fi interactive buttons.
## Plays ambient theme music on loop.
## Features:
##   - Operative Callsign input (saved across sessions for credits)
##   - Credits screen attributing dreadcomrade, soundtrack, and the player!
##   - Credits screen attributing dreadcomrade, soundtrack, and the player!
##   - CRT overlay shader covers all UI for a retro industrial monitor feel.
## ==============================================================================

@onready var play_button: Button = %PlayButton
@onready var credits_button: Button = %CreditsButton
@onready var quit_button: Button = %QuitButton
@onready var name_input: LineEdit = %NameInput
@onready var callsign_label: Label = %CallsignLabel
@onready var music_player: AudioStreamPlayer = %MusicPlayer
@onready var crt_overlay: ColorRect = %CRTOverlay

var _credits_modal: Control = null


func _ready() -> void:
	get_tree().quit_on_go_back = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	_setup_callsign_and_play()

	# Connect buttons
	if play_button:
		play_button.pressed.connect(_on_play_pressed)
		_setup_button_hover(play_button)

	if credits_button:
		credits_button.pressed.connect(_on_credits_pressed)
		_setup_button_hover(credits_button)

	if quit_button:
		if OS.has_feature("web"):
			quit_button.visible = false
			if credits_button and play_button:
				credits_button.focus_neighbor_bottom = credits_button.get_path_to(play_button)
				play_button.focus_neighbor_top = play_button.get_path_to(credits_button)
		else:
			quit_button.pressed.connect(_on_quit_pressed)
			_setup_button_hover(quit_button)

	# Setup music
	if music_player:
		music_player.finished.connect(_on_music_finished)
		if not music_player.playing:
			music_player.play()


func _setup_callsign_and_play() -> void:
	if not name_input:
		return

	var current_name: String = ScoreManager.get_player_name()

	name_input.placeholder_text = "ENTER YOUR NAME"
	name_input.max_length = 20
	name_input.text = current_name
	name_input.text_changed.connect(_on_name_changed)
	name_input.gui_input.connect(_on_name_input_gui_input)
	name_input.text_submitted.connect(func(_new_text: String):
		if play_button and not play_button.disabled:
			play_button.grab_focus()
	)

	if callsign_label:
		callsign_label.text = "OPERATIVE CALLSIGN"

	_update_play_button_state()


func _update_play_button_state() -> void:
	if not play_button or not name_input:
		return

	var is_valid: bool = name_input.text.strip_edges().length() >= 2
	play_button.disabled = not is_valid

	if is_valid:
		play_button.modulate = Color(1.0, 1.0, 1.0, 1.0)
	else:
		play_button.modulate = Color(0.4, 0.4, 0.4, 0.5)


func _on_name_changed(new_text: String) -> void:
	ScoreManager.set_player_name(new_text)
	_update_play_button_state()


func _on_play_pressed() -> void:
	var trimmed_name: String = name_input.text.strip_edges() if name_input else ""
	if trimmed_name.length() < 2:
		if name_input:
			name_input.grab_focus()
		return

	# Save the operative's callsign for credits tribute
	ScoreManager.set_player_name(trimmed_name)

	# CRT power surge & sweep acceleration on launch
	if crt_overlay and crt_overlay.material:
		crt_overlay.material.set_shader_parameter("intensity", 2.0)
		crt_overlay.material.set_shader_parameter("sweep_speed", 0.6)
		crt_overlay.material.set_shader_parameter("sweep_brightness", 0.22)
		crt_overlay.material.set_shader_parameter("sweep_distort", 0.006)
		crt_overlay.material.set_shader_parameter("noise_strength", 0.10)
		crt_overlay.material.set_shader_parameter("flicker", 0.06)

	# Fade out menu music before transitioning so it doesn't bleed into the loading screen
	if music_player and music_player.playing:
		var tw := create_tween()
		tw.tween_property(music_player, "volume_db", -80.0, 0.3)
		tw.tween_callback(music_player.stop)

	await get_tree().create_timer(0.35).timeout
	get_tree().change_scene_to_file("res://ui/loading_screen.tscn")


func _on_credits_pressed() -> void:
	if name_input:
		var trimmed := name_input.text.strip_edges()
		if not trimmed.is_empty():
			ScoreManager.set_player_name(trimmed)
	if not _credits_modal:
		_credits_modal = UIModals.build_credits_modal(self)
		if crt_overlay:
			move_child(_credits_modal, crt_overlay.get_index())
	else:
		UIModals.refresh_credits_player(_credits_modal)
	_credits_modal.visible = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _credits_modal and _credits_modal.visible:
			_credits_modal.visible = false
		elif not OS.has_feature("web"):
			get_tree().quit()


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		TouchHelper.notify_screen_touch()


func _on_name_input_gui_input(event: InputEvent) -> void:
	if not TouchHelper.is_mobile_web():
		return
	var tapped := false
	if event is InputEventScreenTouch and event.pressed:
		tapped = true
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tapped = true
	if tapped and not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		var cur_safe := name_input.text.replace("\\", "").replace("'", "")
		var js := "window.prompt('ENTER OPERATIVE CALLSIGN (2-20 CHARS):', '%s')" % cur_safe
		var res = JavaScriptBridge.eval(js, true)
		if res != null:
			var entered := str(res).strip_edges().left(20)
			name_input.text = entered
			_on_name_changed(entered)


func _on_quit_pressed() -> void:
	if not OS.has_feature("web"):
		get_tree().quit()


func _on_music_finished() -> void:
	if music_player:
		music_player.play()


func _setup_button_hover(btn: Button) -> void:
	btn.mouse_entered.connect(func():
		var tween := create_tween()
		tween.tween_property(btn, "modulate", Color(1.15, 1.15, 1.15), 0.1)
	)
	btn.mouse_exited.connect(func():
		var tween := create_tween()
		tween.tween_property(btn, "modulate", Color.WHITE, 0.1)
	)
