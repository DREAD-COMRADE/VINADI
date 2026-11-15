extends Node3D
class_name GameplaySetup

## ==============================================================================
## VINADI — GAMEPLAY LEVEL PACK SETUP
## Drop this scene into any new level to instantly have:
## - Player & Camera Controller (with Gasmask Lens & Breathing overlay)
## - Player Start (Spawn location & direction)
## - GameUI Coordinator (20-second timer, Win/Loss popups, Pause menu)
## - Cinematic Industrial HUD (Timer digits, Objectives, Gas Mask integrity)
## - Mobile Touch Controls (Virtual Joystick & Action buttons)
## - Debug Overlay (F3 toggle)
## - In-Game Background Music Player
## ==============================================================================

@export_group("Level Timer")
## Total countdown seconds for this level
@export var total_time: float = 20.0

@export_group("Objectives")
## Heading label shown on the HUD (e.g. "Objective :")
@export var objective_heading: String = "Objective :"
## Main objective description shown on the HUD
@export var objective_text: String = "Evacuate to Decontamination Chamber"

@export_group("Audio")
## Whether background music plays automatically in this level
@export var play_music: bool = true
## Background music audio stream
@export var background_music: AudioStream = preload("res://assets/VINADI_theme.wav")
## Music volume in dB
@export_range(-40.0, 10.0, 0.5) var music_volume_db: float = -4.0


func _ready() -> void:
	_configure_game_ui()
	_configure_hud()
	_configure_music()


func _configure_game_ui() -> void:
	var game_ui: Node = get_node_or_null("GameUI")
	if game_ui:
		game_ui.set("total_time", total_time)
		game_ui.set("time_remaining", total_time)


func _configure_hud() -> void:
	var hud: Node = get_node_or_null("UI")
	if hud and hud.has_method("apply_objective"):
		hud.call("apply_objective", objective_heading, objective_text)
	if hud and hud.has_method("set_countdown"):
		hud.call("set_countdown", total_time, total_time)


func _configure_music() -> void:
	var music_player: AudioStreamPlayer = get_node_or_null("InGameMusicPlayer") as AudioStreamPlayer
	if music_player:
		if background_music:
			music_player.stream = background_music
		music_player.volume_db = music_volume_db
		if play_music:
			if not music_player.playing:
				music_player.play()
		else:
			music_player.stop()


## Helper method to get the Player instance
func get_player() -> CharacterBody3D:
	return get_node_or_null("Player") as CharacterBody3D


## Helper method to get the PlayerStart marker
func get_player_start() -> Marker3D:
	return get_node_or_null("PlayerStart") as Marker3D
