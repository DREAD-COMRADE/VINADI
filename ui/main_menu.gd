extends Control

const UIModals = preload("res://ui/ui_modals.gd")

## ==============================================================================
## VINADI — MAIN MENU CONTROLLER
## Displays title, backdrop, gas mask emblem, and sci-fi interactive buttons.
## Plays ambient theme music on loop.
## Features:
##   - Operative Callsign input (saved across sessions for scoreboard & credits)
##   - Live Scoreboard / Records viewer (ranks, completion times, status)
##   - Credits screen attributing dreadcomrade, soundtrack, and the player!
##   - CRT overlay shader covers all UI for a retro industrial monitor feel.
## ==============================================================================

@onready var play_button: Button = %PlayButton
@onready var scoreboard_button: Button = %ScoreboardButton
@onready var credits_button: Button = %CreditsButton
@onready var quit_button: Button = %QuitButton
@onready var name_input: LineEdit = %NameInput
@onready var music_player: AudioStreamPlayer = %MusicPlayer
@onready var crt_overlay: ColorRect = %CRTOverlay

var _scoreboard_modal: Control = null
var _credits_modal: Control = null


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# Initialize player name
	if name_input:
		var current_name: String = ScoreManager.get_player_name()
		name_input.text = current_name
		name_input.placeholder_text = "ENTER YOUR NAME"
		name_input.text_changed.connect(_on_name_changed)
		name_input.text_submitted.connect(func(_new_text: String): play_button.grab_focus())

	# Connect buttons
	if play_button:
		play_button.pressed.connect(_on_play_pressed)
		_setup_button_hover(play_button)
		play_button.grab_focus()

	if scoreboard_button:
		scoreboard_button.pressed.connect(_on_scoreboard_pressed)
		_setup_button_hover(scoreboard_button)

	if credits_button:
		credits_button.pressed.connect(_on_credits_pressed)
		_setup_button_hover(credits_button)

	if quit_button:
		quit_button.pressed.connect(_on_quit_pressed)
		_setup_button_hover(quit_button)

	# Setup music
	if music_player:
		music_player.finished.connect(_on_music_finished)
		if not music_player.playing:
			music_player.play()


func _on_name_changed(new_text: String) -> void:
	ScoreManager.set_player_name(new_text)


func _on_play_pressed() -> void:
	# Ensure the latest typed name is saved before launching
	if name_input:
		ScoreManager.set_player_name(name_input.text)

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


func _on_scoreboard_pressed() -> void:
	if not _scoreboard_modal:
		_scoreboard_modal = UIModals.build_scoreboard_modal(self)
		if crt_overlay:
			move_child(_scoreboard_modal, crt_overlay.get_index())
	else:
		UIModals.refresh_scoreboard_data(_scoreboard_modal)
	_scoreboard_modal.visible = true


func _on_credits_pressed() -> void:
	if not _credits_modal:
		_credits_modal = UIModals.build_credits_modal(self)
		if crt_overlay:
			move_child(_credits_modal, crt_overlay.get_index())
	else:
		UIModals.refresh_credits_player(_credits_modal)
	_credits_modal.visible = true


func _on_quit_pressed() -> void:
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
