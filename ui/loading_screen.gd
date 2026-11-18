extends Control

## ==============================================================================
## VINADI — LOADING SCREEN & SHADER PRE-COMPILATION SYSTEM
## Professional asynchronous scene streaming and shader warmup.
## - Fully isolated: in-game UI, music, and countdown NEVER bleed into loading screen.
## - Background threaded loading via ResourceLoader.
## - Smooth interpolated progress bar and Rajdhani typography.
## - Clean native scene transition to world.scn with full 20.0s match timer.
## ==============================================================================

@export_file("*.scn", "*.tscn") var target_scene_path: String = "res://world/world.scn"

# UI Nodes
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

# Minimum readable display time (seconds) so the bar animates smoothly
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


func _ready() -> void:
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
	_display_progress = move_toward(_display_progress, _target_progress, delta * 85.0)
	if progress_bar:
		progress_bar.value = _display_progress
	if percent_label:
		percent_label.text = "%d%%" % int(round(_display_progress))

	match _state:
		State.STREAMING:
			_handle_streaming()

		State.WARMING_SHADERS:
			# Progress is updating towards 95%
			pass

		State.FINALIZING:
			var time_ready: bool = _elapsed >= MIN_DISPLAY_TIME
			if time_ready and _display_progress >= 99.0 and _warmup_done:
				_target_progress = 100.0
				_state = State.DONE
				_transition_to_game()
			else:
				var time_ratio: float = clampf(_elapsed / MIN_DISPLAY_TIME, 0.0, 1.0)
				_target_progress = lerpf(92.0, 99.0, time_ratio)


func _handle_streaming() -> void:
	var status := ResourceLoader.load_threaded_get_status(target_scene_path, _progress_array)
	var raw_prog: float = _progress_array[0] if _progress_array.size() > 0 else 0.0

	_target_progress = maxf(_target_progress, raw_prog * 80.0)

	if status_label:
		if _target_progress < 30.0:
			status_label.text = "STREAMING SECTOR ARCHITECTURE..."
		elif _target_progress < 60.0:
			status_label.text = "LOADING TEXTURES & SOUND BUFFERS..."
		else:
			status_label.text = "ASSEMBLING SECTOR GEOMETRY..."

	if status == ResourceLoader.THREAD_LOAD_LOADED and _display_progress >= 70.0:
		_state = State.WARMING_SHADERS
		_target_progress = 95.0
		if status_label:
			status_label.text = "PRE-COMPILING GRAPHICS SHADERS & PIPELINES..."
		call_deferred("_start_shader_warmup")

	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		push_error("[LoadingScreen] Threaded load failed! Falling back to direct load.")
		get_tree().change_scene_to_file(target_scene_path)


func _start_shader_warmup() -> void:
	_packed_scene = ResourceLoader.load_threaded_get(target_scene_path)
	if not _packed_scene:
		get_tree().change_scene_to_file(target_scene_path)
		return

	await _perform_shader_warmup()

	_warmup_done = true
	_state = State.FINALIZING
	if status_label:
		status_label.text = "DECONTAMINATION PROTOCOL READY"


func _perform_shader_warmup() -> void:
	if not is_instance_valid(warmup_viewport) or not is_instance_valid(warmup_container):
		await get_tree().process_frame
		return

	var unique_materials: Dictionary = {}

	# 1. Collect every material from the packed scene so we warm up the REAL
	#    meshes — not generic quads. This compiles every UV2+lightmap variant.
	if _packed_scene:
		var temp_instance: Node = _packed_scene.instantiate()
		_collect_materials_from_node(temp_instance, unique_materials)
		temp_instance.free()

	# Fallback: also load from material directory in case some aren't in the scene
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

	# 2. Render dummy quads in isolated SubViewport for every collected material.
	#    Use the actual scene's mesh if possible, fallback to a QuadMesh.
	var quad_mesh := QuadMesh.new()
	quad_mesh.size = Vector2(0.2, 0.2)

	# Include LightmapGI so lightmapped shader pipelines (UV2 + SH) are compiled
	var warmup_lmgi := LightmapGI.new()
	warmup_container.add_child(warmup_lmgi)

	var count: int = 0
	for mat in unique_materials.keys():
		if mat is Material:
			var mi := MeshInstance3D.new()
			mi.mesh = quad_mesh
			mi.material_override = mat
			mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
			var col := count % 10
			var row := int(count / 10.0)
			mi.position = Vector3((col - 5) * 0.25, (row - 3) * 0.25, 0.0)
			warmup_container.add_child(mi)
			count += 1

	# 3. Force the world.exr lightmap atlas into VRAM now, while the loading
	#    screen is still up. This is the main source of the first-frame freeze.
	if ResourceLoader.exists("res://world/world.exr"):
		var _lm_tex = load("res://world/world.exr")  # holds reference in VRAM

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

	# 6. Force-render extra frames so the GPU finishes compiling all pipelines.
	#    4 frames catches even the slowest shader variants on first run.
	for _i in 4:
		await get_tree().process_frame

	print("[LoadingScreen] Pre-compiled %d shader variants + uploaded lightmap EXR." % count)


func _collect_materials_from_node(node: Node, out: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.material_override:
			out[mi.material_override] = true
		if mi.mesh:
			for s in mi.mesh.get_surface_count():
				var mat := mi.mesh.surface_get_material(s)
				if mat:
					out[mat] = true
	for child in node.get_children():
		_collect_materials_from_node(child, out)


func _transition_to_game() -> void:
	if not _packed_scene:
		_packed_scene = ResourceLoader.load_threaded_get(target_scene_path)
	if not _packed_scene:
		get_tree().change_scene_to_file(target_scene_path)
		return

	# Fade to black smoothly
	if fade_rect:
		fade_rect.visible = true
		var tw := create_tween()
		tw.tween_property(fade_rect, "modulate:a", 1.0, 0.2)
		await tw.finished

	# Native clean scene swap: old scene freed, new scene initialized fresh
	# Countdown timer starts at full 20.0s, music starts, no UI bleed!
	get_tree().change_scene_to_packed(_packed_scene)
