extends Control

## ==============================================================================
## VINADI — LOADING SCREEN & SHADER PRE-COMPILATION SYSTEM
## Provides smooth background scene streaming and pre-compiles all materials,
## shaders, and GPU pipelines off-screen to prevent in-game hitching / stutter.
## Styled with Rajdhani typography and clean white progress bar (new_theme.tres).
## ==============================================================================

@export_file("*.scn", "*.tscn") var target_scene_path: String = "res://world/world.scn"

# UI Nodes (safe references so user changes to loading_screen.tscn won't crash)
@onready var progress_bar: ProgressBar = get_node_or_null("%ProgressBar")
@onready var percent_label: Label = get_node_or_null("%PercentLabel")
@onready var status_label: Label = get_node_or_null("%StatusLabel")
@onready var tips_label: Label = get_node_or_null("%TipsLabel")
@onready var emblem: TextureRect = get_node_or_null("%Emblem")
@onready var fade_rect: ColorRect = get_node_or_null("%FadeRect")

# Offscreen shader warmup nodes
@onready var warmup_viewport: SubViewport = get_node_or_null("%WarmupViewport")
@onready var warmup_container: Node3D = get_node_or_null("%WarmupContainer")
@onready var warmup_camera: Camera3D = get_node_or_null("%WarmupCamera")

enum State {
	START,
	STREAMING,
	INSTANTIATING,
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
var _world_instance: Node = null

# Minimum time the loading screen is shown before transitioning (seconds).
# Ensures shaders/PSOs are fully compiled and GPU is warmed up.
const MIN_DISPLAY_TIME: float = 20.0
var _elapsed: float = 0.0
var _warmup_done: bool = false

const TIPS := [
	"MOVEMENT: SPRINT (SHIFT) · BOOST (Q) · SLIDE (CTRL) · JUMP (SPACE)",
	"BOOST ASSIST: SPRINT INTO A BOOST, THEN SLIDE TO CARRY MAXIMUM SPEED",
	"FILTER INTEGRITY: EXPOSURE TO AIRBORNE GAS ACCELERATES MASK DEGRADATION",
	"OBJECTIVE: REACH THE DECONTAMINATION CHAMBER BEFORE TIME RUNS OUT",
	"MOMENTUM: SLIDES PRESERVE EXISTING SPEED WITHOUT BURNING BOOST ENERGY"
]


func _ready() -> void:
	# Ensure loading screen renders in front of any background 3D world
	z_index = 100
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Ensure mouse is visible during loading
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# Automatically prefer world.scn if it exists, fallback to world.tscn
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

	# Begin threaded background loading
	var err := ResourceLoader.load_threaded_request(target_scene_path, "", true)
	if err != OK:
		push_error("[LoadingScreen] Failed to start threaded load for: " + target_scene_path)
		# Fallback direct load
		get_tree().change_scene_to_file(target_scene_path)
		return

	_state = State.STREAMING


func _process(delta: float) -> void:
	_elapsed += delta

	# Breathing emblem animation
	_pulse_time += delta * 3.0
	if emblem:
		emblem.modulate.a = 0.75 + sin(_pulse_time) * 0.2

	# Tips rotation
	_tip_time += delta
	if _tip_time >= 3.5:
		_tip_time = 0.0
		_tip_index = (_tip_index + 1) % TIPS.size()
		if tips_label:
			var tw := create_tween()
			tw.tween_property(tips_label, "modulate:a", 0.0, 0.15)
			tw.tween_callback(func(): tips_label.text = TIPS[_tip_index])
			tw.tween_property(tips_label, "modulate:a", 0.7, 0.15)

	# Smooth progress bar interpolation
	_display_progress = move_toward(_display_progress, _target_progress, delta * 95.0)
	if progress_bar:
		progress_bar.value = _display_progress
	if percent_label:
		percent_label.text = "%d%%" % int(round(_display_progress))

	match _state:
		State.STREAMING:
			_handle_streaming()

		State.INSTANTIATING:
			# Progress is updating towards 75%
			pass

		State.WARMING_SHADERS:
			# Progress is updating towards 95%
			pass

		State.FINALIZING:
			# Hold until BOTH warmup is done AND minimum display time has passed
			var time_ready: bool = _elapsed >= MIN_DISPLAY_TIME
			if not time_ready:
				# Crawl 95→99 over remaining time, never hitting 100 until ready
				var time_ratio: float = clampf(_elapsed / MIN_DISPLAY_TIME, 0.0, 1.0)
				_target_progress = lerpf(95.0, 99.0, time_ratio)
				if status_label:
					var secs_left: int = int(ceil(MIN_DISPLAY_TIME - _elapsed))
					status_label.text = "SYSTEM READY IN %d..." % secs_left
			else:
				_target_progress = 100.0
				if _display_progress >= 99.5 and _warmup_done:
					_state = State.DONE
					_transition_to_game()


func _handle_streaming() -> void:
	var status := ResourceLoader.load_threaded_get_status(target_scene_path, _progress_array)
	var raw_prog: float = _progress_array[0] if _progress_array.size() > 0 else 0.0

	# 0.0 to 1.0 mapped to 0.0 to 65.0
	_target_progress = maxf(_target_progress, raw_prog * 65.0)

	if status_label:
		if _target_progress < 22.0:
			status_label.text = "STREAMING SECTOR ARCHITECTURE..."
		elif _target_progress < 45.0:
			status_label.text = "LOADING TEXTURES & SOUND BUFFERS..."
		else:
			status_label.text = "ASSEMBLING SECTOR GEOMETRY..."

	if status == ResourceLoader.THREAD_LOAD_LOADED and _display_progress >= 60.0:
		_state = State.INSTANTIATING
		_target_progress = 75.0
		if status_label:
			status_label.text = "CONSTRUCTING FACILITY HIERARCHY..."
		call_deferred("_start_instantiation_and_warmup")

	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		push_error("[LoadingScreen] Threaded load failed! Falling back to direct load.")
		get_tree().change_scene_to_file(target_scene_path)


func _start_instantiation_and_warmup() -> void:
	var packed: PackedScene = ResourceLoader.load_threaded_get(target_scene_path)
	if not packed:
		get_tree().change_scene_to_file(target_scene_path)
		return

	# 1. Instantiate the world scene
	_world_instance = packed.instantiate()

	# 2. Add the world to the tree NOW behind the loading screen!
	# We freeze its game logic, physics, and timer while the loading screen is still active.
	_world_instance.process_mode = Node.PROCESS_MODE_DISABLED
	get_tree().root.add_child.call_deferred(_world_instance)
	if not _world_instance.is_inside_tree():
		await _world_instance.tree_entered

	# Ensure mouse remains visible during loading screen even if player._ready captured it
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	_state = State.WARMING_SHADERS
	_target_progress = 95.0
	if status_label:
		status_label.text = "PRE-COMPILING GRAPHICS SHADERS & PIPELINES..."

	# 3. Allow Godot's Forward+ renderer and GPU driver to compile the REAL world
	# shaders, shadow maps, and environment for several frames in the background!
	for i in range(4):
		await get_tree().process_frame

	# 4. Also warm up standalone shaders and particle systems
	await _perform_shader_warmup()

	# Ready to finalize — wait for both warmup AND min display time
	_warmup_done = true
	_state = State.FINALIZING
	# Don't force target to 100 here — let the FINALIZING handler drive it
	# based on elapsed time so the bar crawls naturally
	if status_label:
		status_label.text = "DECONTAMINATION PROTOCOL READY"


## Collects all unique materials and renders them off-screen for 2 frames
## to force graphics driver shader & PSO cache compilation before player spawns.
func _perform_shader_warmup() -> void:
	if not is_instance_valid(warmup_viewport) or not is_instance_valid(warmup_container):
		await get_tree().process_frame
		return

	var unique_materials: Dictionary = {}

	# 1. Collect materials from the instantiated world
	if _world_instance:
		for mesh_node in _world_instance.find_children("*", "MeshInstance3D", true, false):
			if mesh_node is MeshInstance3D:
				if mesh_node.material_override:
					unique_materials[mesh_node.material_override] = true
				if mesh_node.mesh:
					for s in range(mesh_node.mesh.get_surface_count()):
						var mat = mesh_node.get_surface_override_material(s)
						if not mat:
							mat = mesh_node.mesh.surface_get_material(s)
						if mat:
							unique_materials[mat] = true

	# 2. Collect materials from the material directory
	var mat_files := [
		"res://material/chamber.tres",
		"res://material/pipe_valve.tres",
		"res://material/red_pipe.tres",
		"res://material/yellow_pipe.tres",
		"res://material/Cast Concrete Wall.tres",
		"res://material/cinderblock wall_v2.tres",
		"res://material/cinderblock wall_v2A.tres",
		"res://material/cinderblock wall_v2B.tres",
		"res://material/Flooring Concrete.tres",
		"res://material/concrete_wall.tres",
		"res://material/wall_pipe.tres",
		"res://material/Weathered Rusty Shutter.tres"
	]
	for path in mat_files:
		if ResourceLoader.exists(path):
			var res = load(path)
			if res is Material:
				unique_materials[res] = true

	# 3. Create dummy quads in front of the warmup camera
	var quad_mesh := QuadMesh.new()
	quad_mesh.size = Vector2(0.2, 0.2)

	var count: int = 0
	for mat in unique_materials.keys():
		if mat is Material:
			var mi := MeshInstance3D.new()
			mi.mesh = quad_mesh
			mi.material_override = mat
			# Arrange in a grid in front of the warmup camera
			var col := count % 10
			var row := int(count / 10.0)
			mi.position = Vector3((col - 5) * 0.25, (row - 3) * 0.25, 0.0)
			warmup_container.add_child(mi)
			count += 1

	# 4. Warm up fullscreen post-process gasmask lens shader
	if ResourceLoader.exists("res://shaders/gasmask_lens.gdshader"):
		var lens_shader: Shader = load("res://shaders/gasmask_lens.gdshader")
		if lens_shader:
			var sm := ShaderMaterial.new()
			sm.shader = lens_shader
			var cr := ColorRect.new()
			cr.material = sm
			cr.size = Vector2(128, 128)
			warmup_viewport.add_child(cr)

	# 5. Warm up gas hazard particle shader
	if ResourceLoader.exists("res://material/vinadi_pressurized_gas_process_material.tres"):
		var part_mat = load("res://material/vinadi_pressurized_gas_process_material.tres")
		if part_mat:
			var particles := GPUParticles3D.new()
			particles.process_material = part_mat
			particles.draw_pass_1 = quad_mesh
			particles.amount = 4
			particles.one_shot = true
			particles.emitting = true
			warmup_container.add_child(particles)

	# Render for 2 full frames to force GPU pipeline compilation
	await get_tree().process_frame
	await get_tree().process_frame

	print("[LoadingScreen] Successfully pre-compiled %d materials and shaders!" % count)


func _transition_to_game() -> void:
	if not _world_instance:
		get_tree().change_scene_to_file(target_scene_path)
		return

	# 1. Ensure the match timer is at full duration (20.0s)
	var guis := get_tree().get_nodes_in_group("game_ui")
	for gui in guis:
		if "total_time" in gui:
			gui.set("time_remaining", float(gui.get("total_time")))
		if "is_running" in gui:
			gui.set("is_running", true)

	# 2. Ensure player is placed safely at spawn with full stats
	for node in _world_instance.find_children("*", "Marker3D", true, false):
		if node.has_method("_teleport_player"):
			node._teleport_player()
			break

	var players := get_tree().get_nodes_in_group("player")
	for p in players:
		if "gas_mask_durability" in p and "max_gas_mask_durability" in p:
			p.set("gas_mask_durability", float(p.get("max_gas_mask_durability")))
		if "boost_energy" in p and "boost_energy_max" in p:
			p.set("boost_energy", float(p.get("boost_energy_max")))

	# 3. Reset chamber doors so they are fully open
	var doors := get_tree().get_nodes_in_group("chamber_door")
	for d in doors:
		if d.has_method("reset_door"):
			d.reset_door()

	# 4. Enable world processing so gameplay starts immediately at full FPS
	_world_instance.process_mode = Node.PROCESS_MODE_INHERIT
	get_tree().current_scene = _world_instance

	# 5. Capture mouse for FPS gameplay
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	# 6. Smooth crossfade out of the loading screen overlay
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 0.0, 0.25)
	await tw.finished
	queue_free()
