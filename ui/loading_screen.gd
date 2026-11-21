extends CanvasLayer

## ==============================================================================
## VINADI — LOADING SCREEN & LIVE IN-PLACE SHADER PRE-COMPILATION SYSTEM
## 1. Top-Level Canvas Layer (layer = 100):
##    Guaranteed to render ON TOP of all 3D passes, GasmaskOverlay (layer 4),
##    and GameUI (layer 6). Clean, crisp loading UI with zero distortion bleeding.
## 2. Universal Audio Silencing:
##    Mutes Master audio bus and pauses all world audio players during loading,
##    preventing any music leakage at 60% or from deferred calls. Future-proof for
##    any custom menu or in-game music tracks.
## 3. Live In-Place Real-World Frustum Tour:
##    Precompiles all sector shaders, materials, and lightmap passes across 10 waypoints
##    while pumping OS events (eliminates mid-game freezes and "Not Responding").
## 4. Off-Screen Screen-Reading Shader Warmup:
##    Pre-allocates the 7.0 MB hint_screen_texture backbuffer on a hidden sub-layer (layer 1)
##    completely behind the loading screen.
## ==============================================================================

@export_file("*.scn", "*.tscn") var target_scene_path: String = "res://world/world.scn"

# UI Nodes
@onready var progress_bar: ProgressBar = get_node_or_null("%ProgressBar")
@onready var percent_label: Label = get_node_or_null("%PercentLabel")
@onready var status_label: Label = get_node_or_null("%StatusLabel")
@onready var tips_label: Label = get_node_or_null("%TipsLabel")
@onready var emblem: TextureRect = get_node_or_null("%Emblem")
@onready var fade_rect: ColorRect = get_node_or_null("%FadeRect")
@onready var background: TextureRect = get_node_or_null("Background")
@onready var dimmer_overlay: ColorRect = get_node_or_null("DimmerOverlay")
@onready var center_content: CenterContainer = get_node_or_null("CenterContent")
@onready var bottom_container: MarginContainer = get_node_or_null("BottomContainer")

enum State {
	START,
	STREAMING,
	WARMING_SHADERS,
	FINALIZING,
	DONE
}

var _state: State = State.START
var _progress_array: Array = []
var _target_progress: float = 0.0
var _display_progress: float = 0.0
var _pulse_time: float = 0.0
var _tip_time: float = 0.0
var _tip_index: int = 0
var _packed_scene: PackedScene = null
var _world_instance: Node = null
var _suppressed_canvas_layers: Array[CanvasLayer] = []

const MIN_DISPLAY_TIME: float = 1.2
var _elapsed: float = 0.0
var _warmup_done: bool = false

const TIPS := [
	"MOVEMENT: SPRINT (SHIFT) · BOOST (Q) · SLIDE (CTRL) · JUMP (SPACE)",
	"BOOST ASSIST: SPRINT INTO A BOOST, THEN SLIDE TO CARRY MAXIMUM SPEED",
	"FILTER INTEGRITY: EXPOSURE TO AIRBORNE GAS ACCELERATES MASK DEGRADATION",
	"OBJECTIVE: REACH THE DECONTAMINATION CHAMBER BEFORE TIME RUNS OUT",
	"MOMENTUM: SLIDES PRESERVE EXISTING SPEED WITHOUT BURNING BOOST ENERGY"
]

const SECTOR_WAYPOINTS := [
	{"pos": Vector3(11.0, 2.5, 18.0), "name": "Spawn Chamber"},
	{"pos": Vector3(22.0, 2.5, 18.0), "name": "Service Conduit"},
	{"pos": Vector3(34.0, 2.5, 19.8), "name": "Corridor Turn"},
	{"pos": Vector3(45.0, 2.5, 11.0), "name": "Central Spine"},
	{"pos": Vector3(65.0, 2.5, 5.0),  "name": "Walkway Overlook"},
	{"pos": Vector3(74.0, 0.5, -7.0), "name": "Lower Ramp"},
	{"pos": Vector3(91.0, 2.5, 12.5), "name": "South Transfer Corridor"},
	{"pos": Vector3(110.0, 2.5, 5.0), "name": "Decon Access Corridor"},
	{"pos": Vector3(125.0, 2.5, 0.0), "name": "Decon Chamber Entrance"},
	{"pos": Vector3(135.0, 2.5, 0.0), "name": "Chamber Interior"},
]


# ---- PerfLogger helpers (safe if the autoload is missing)
func _pb(label: String) -> void:
	var p := get_node_or_null("/root/PerfLogger")
	if p:
		p.section_begin(label)


func _pe(label: String) -> void:
	var p := get_node_or_null("/root/PerfLogger")
	if p:
		p.section_end(label)


func _pm(label: String) -> void:
	var p := get_node_or_null("/root/PerfLogger")
	if p:
		p.mark(label)


func _ready() -> void:
	# Layer 100 guarantees loading screen renders above all in-game CanvasLayers (Gasmask=4, GameUI=6)
	layer = 100
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# Silence master audio bus so no sound or music leaks during loading
	AudioServer.set_bus_mute(0, true)

	if target_scene_path == "res://world/world.tscn" and ResourceLoader.exists("res://world/world.scn"):
		target_scene_path = "res://world/world.scn"
	elif not ResourceLoader.exists(target_scene_path):
		if ResourceLoader.exists("res://world/world.scn"):
			target_scene_path = "res://world/world.scn"
		elif ResourceLoader.exists("res://world/world.tscn"):
			target_scene_path = "res://world/world.tscn"

	if progress_bar:
		progress_bar.value = 0.0
	if percent_label:
		percent_label.text = "0%"
	if status_label:
		status_label.text = "INITIALIZING SYSTEM THREADS..."
	if tips_label:
		tips_label.text = TIPS[0]
	if fade_rect:
		fade_rect.modulate = Color(1, 1, 1, 0)
		fade_rect.visible = false

	_pm("LS: threaded load requested")
	var err := ResourceLoader.load_threaded_request(target_scene_path, "", true)
	if err != OK:
		push_error("[LoadingScreen] Failed to start threaded load for: " + target_scene_path)
		AudioServer.set_bus_mute(0, false)
		get_tree().change_scene_to_file(target_scene_path)
		return

	_state = State.STREAMING


func _process(delta: float) -> void:
	_elapsed += delta

	_pulse_time += delta * 3.0
	if emblem:
		emblem.modulate.a = 0.75 + sin(_pulse_time) * 0.2

	_tip_time += delta
	if _tip_time >= 3.5:
		_tip_time = 0.0
		_tip_index = (_tip_index + 1) % TIPS.size()
		if tips_label:
			var tw := create_tween()
			tw.tween_property(tips_label, "modulate:a", 0.0, 0.15)
			tw.tween_callback(func(): tips_label.text = TIPS[_tip_index])
			tw.tween_property(tips_label, "modulate:a", 0.7, 0.15)

	_display_progress = move_toward(_display_progress, _target_progress, delta * 95.0)
	if progress_bar:
		progress_bar.value = _display_progress
	if percent_label:
		percent_label.text = "%d%%" % int(round(_display_progress))

	match _state:
		State.STREAMING:
			_handle_streaming()

		State.WARMING_SHADERS:
			pass

		State.FINALIZING:
			var time_ready: bool = _elapsed >= MIN_DISPLAY_TIME
			if time_ready and _display_progress >= 99.0 and _warmup_done:
				_target_progress = 100.0
				_state = State.DONE
				_transition_to_game()
			else:
				var time_ratio: float = clampf(_elapsed / MIN_DISPLAY_TIME, 0.0, 1.0)
				_target_progress = lerpf(94.0, 99.0, time_ratio)


func _handle_streaming() -> void:
	var status := ResourceLoader.load_threaded_get_status(target_scene_path, _progress_array)
	var raw_prog: float = _progress_array[0] if _progress_array.size() > 0 else 0.0

	_target_progress = maxf(_target_progress, raw_prog * 65.0)

	if status_label:
		if _target_progress < 25.0:
			status_label.text = "STREAMING SECTOR ARCHITECTURE..."
		elif _target_progress < 45.0:
			status_label.text = "LOADING TEXTURES & SOUND BUFFERS..."
		else:
			status_label.text = "ASSEMBLING SECTOR GEOMETRY..."

	if status == ResourceLoader.THREAD_LOAD_LOADED and _display_progress >= 60.0:
		_state = State.WARMING_SHADERS
		_target_progress = 68.0
		if status_label:
			status_label.text = "PRE-COMPILING GRAPHICS SHADERS & PIPELINES..."
		_pm("LS: threaded load finished, warmup starting")
		call_deferred("_start_shader_warmup")

	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		_state = State.DONE
		set_process(false)
		push_error("[LoadingScreen] Threaded load failed! Falling back to direct load.")
		AudioServer.set_bus_mute(0, false)
		get_tree().change_scene_to_file(target_scene_path)


func _start_shader_warmup() -> void:
	_pb("LS load_threaded_get (finalize packed scene)")
	_packed_scene = ResourceLoader.load_threaded_get(target_scene_path)
	_pe("LS load_threaded_get (finalize packed scene)")
	if not _packed_scene:
		AudioServer.set_bus_mute(0, false)
		get_tree().change_scene_to_file(target_scene_path)
		return

	await _perform_live_frustum_tour()

	_warmup_done = true
	_state = State.FINALIZING
	_pm("LS: warmup done")
	if status_label:
		status_label.text = "DECONTAMINATION PROTOCOL READY"


func _perform_live_frustum_tour() -> void:
	# 1. Instantiate world.scn directly into the scene tree behind this loading screen
	_pb("LS 1 in-place world instantiation")
	_world_instance = _packed_scene.instantiate()
	get_tree().root.add_child(_world_instance)
	get_tree().root.move_child(_world_instance, 0)
	_pe("LS 1 in-place world instantiation")

	# 2. Silence all audio and stop all music in the world instance
	AudioServer.set_bus_mute(0, true)
	_silence_all_audio(_world_instance)

	# 3. Suppress all child CanvasLayers in the world (GasmaskOverlay layer 4, GameUI layer 6)
	_suppressed_canvas_layers.clear()
	for child in _world_instance.find_children("*", "CanvasLayer", true, false):
		if child is CanvasLayer:
			child.visible = false
			_suppressed_canvas_layers.append(child)

	# 4. Suppress player controls & camera
	var player: Node = _world_instance.find_child("Player", true, false)
	if not player:
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			player = players[0]
	if player:
		if player.has_method("disable_controls"):
			player.disable_controls()
		var pcam = player.find_child("Camera3D", true, false)
		if pcam and pcam is Camera3D:
			pcam.current = false

	# 5. Pause match countdown timer
	var game_ui: Node = _world_instance.find_child("GameUI", true, false)
	if not game_ui:
		var guis := get_tree().get_nodes_in_group("game_ui")
		if guis.size() > 0:
			game_ui = guis[0]
	if game_ui:
		game_ui.set("is_running", false)

	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# 6. Create temporary high-FOV tour camera
	var tour_cam := Camera3D.new()
	tour_cam.name = "ShaderTourCamera"
	tour_cam.fov = 95.0
	tour_cam.far = 300.0
	_world_instance.add_child(tour_cam)
	tour_cam.current = true

	# 7. Sweep 360 degrees across all facility sectors
	_pb("LS 2 real-world sector frustum tour")
	var total_waypoints: int = SECTOR_WAYPOINTS.size()
	var total_steps: int = total_waypoints * 4
	var step_idx: int = 0

	for i in range(total_waypoints):
		var wp_data: Dictionary = SECTOR_WAYPOINTS[i]
		var wp_pos: Vector3 = wp_data["pos"]
		var wp_name: String = wp_data["name"]
		tour_cam.global_position = wp_pos

		for rot_deg in [0.0, 90.0, 180.0, 270.0]:
			tour_cam.rotation = Vector3(0.0, deg_to_rad(rot_deg), 0.0)
			await RenderingServer.frame_post_draw
			step_idx += 1
			_target_progress = lerpf(68.0, 92.0, float(step_idx) / float(total_steps))
			if status_label:
				status_label.text = "PRE-COMPILING SECTOR SHADERS: %s (%d%%)..." % [
					wp_name.to_upper(), int(_target_progress)
				]
	_pe("LS 2 real-world sector frustum tour")

	# 8. Fullscreen main-viewport hint_screen_texture warmup (under a sub-layer, hidden behind Layer 100)
	_pb("LS 3 screen-reading backbuffer & gasmask lens warmup")
	if ResourceLoader.exists("res://shaders/gasmask_lens.gdshader"):
		var lens_shader: Shader = load("res://shaders/gasmask_lens.gdshader")
		if lens_shader:
			var temp_canvas := CanvasLayer.new()
			temp_canvas.layer = 1 # Renders on native viewport behind LoadingScreen (layer 100)
			var lens_rect := ColorRect.new()
			lens_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			lens_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sm := ShaderMaterial.new()
			sm.shader = lens_shader
			sm.set_shader_parameter("lens_distortion", 0.12)
			lens_rect.material = sm
			temp_canvas.add_child(lens_rect)
			_world_instance.add_child(temp_canvas)

			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw

			temp_canvas.queue_free()
	_pe("LS 3 screen-reading backbuffer & gasmask lens warmup")

	# 9. Clean up tour camera and reset chamber doors
	tour_cam.queue_free()

	var doors := get_tree().get_nodes_in_group("chamber_door")
	for d in doors:
		if d.has_method("reset_door"):
			d.reset_door()

	var chambers := get_tree().get_nodes_in_group("decon_chamber")
	for c in chambers:
		if c.has_method("reset_chamber"):
			c.reset_chamber()

	_target_progress = 98.0
	print("[LoadingScreen] Live sector frustum tour complete. All facility shaders pre-compiled.")


func _silence_all_audio(node: Node) -> void:
	if node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
		node.stop()
		node.stream_paused = true
	for child in node.get_children():
		_silence_all_audio(child)


func _transition_to_game() -> void:
	if not is_instance_valid(_world_instance):
		AudioServer.set_bus_mute(0, false)
		get_tree().change_scene_to_file(target_scene_path)
		return

	# Smooth curtain fade-out
	if fade_rect:
		fade_rect.visible = true
		fade_rect.modulate = Color(1, 1, 1, 0)
		var tw := create_tween()
		tw.tween_property(fade_rect, "modulate:a", 1.0, 0.25)
		await tw.finished

	# Restore all world CanvasLayers (GasmaskOverlay layer 4, GameUI layer 6)
	for cl in _suppressed_canvas_layers:
		if is_instance_valid(cl):
			cl.visible = true
	_suppressed_canvas_layers.clear()

	# Restore player camera & controls
	var player: Node = _world_instance.find_child("Player", true, false)
	if not player:
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			player = players[0]
	if player:
		var pcam = player.find_child("Camera3D", true, false)
		if pcam and pcam is Camera3D:
			pcam.current = true
		if player.has_method("enable_controls"):
			player.enable_controls()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# Restore match countdown timer and HUD
	var game_ui: Node = _world_instance.find_child("GameUI", true, false)
	if not game_ui:
		var guis := get_tree().get_nodes_in_group("game_ui")
		if guis.size() > 0:
			game_ui = guis[0]
	if game_ui:
		game_ui.set("time_remaining", game_ui.get("total_time"))
		game_ui.set("is_running", true)

	# Unmute Master audio bus for live gameplay
	AudioServer.set_bus_mute(0, false)

	# Start in-game music clean from 0.0s (supports any custom music uploaded later)
	for p in _world_instance.find_children("*", "AudioStreamPlayer", true, false):
		p.stream_paused = false
		if p.name == "InGameMusicPlayer" or p.name.to_lower().contains("music"):
			p.seek(0.0)
			p.play()

	_pm("LS: handoff to live world scene")
	get_tree().current_scene = _world_instance
	queue_free()
