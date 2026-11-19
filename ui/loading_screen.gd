extends Control

## ==============================================================================
## VINADI — LOADING SCREEN & SHADER PRE-COMPILATION SYSTEM (STAGGERED PIPELINE)
## Eliminates first-launch freezes:
## 1. Staggered shader warmup: Compiles 4 materials per frame, awaiting frame_post_draw.
##    Pumps OS window messages continuously -> Windows NEVER flags "Not Responding"!
## 2. Main-viewport hint_screen_texture warmup: Fullscreen pass pre-allocates the
##    7.0 MB screen-reading backbuffer and compiles gasmask_lens.gdshader,
##    eliminating the 5.3s freeze at t=44s in-game!
## 3. Real particle & proximity-fade warmup: GPUParticles3D and CPUParticles3D are
##    actively emitted to warm up depth-reading and billboard pipelines.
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
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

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

	_display_progress = move_toward(_display_progress, _target_progress, delta * 85.0)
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
				_target_progress = lerpf(92.0, 99.0, time_ratio)


func _handle_streaming() -> void:
	var status := ResourceLoader.load_threaded_get_status(target_scene_path, _progress_array)
	var raw_prog: float = _progress_array[0] if _progress_array.size() > 0 else 0.0

	_target_progress = maxf(_target_progress, raw_prog * 70.0)

	if status_label:
		if _target_progress < 25.0:
			status_label.text = "STREAMING SECTOR ARCHITECTURE..."
		elif _target_progress < 50.0:
			status_label.text = "LOADING TEXTURES & SOUND BUFFERS..."
		else:
			status_label.text = "ASSEMBLING SECTOR GEOMETRY..."

	if status == ResourceLoader.THREAD_LOAD_LOADED and _display_progress >= 65.0:
		_state = State.WARMING_SHADERS
		_target_progress = 75.0
		if status_label:
			status_label.text = "PRE-COMPILING GRAPHICS SHADERS & PIPELINES..."
		_pm("LS: threaded load finished, warmup starting")
		call_deferred("_start_shader_warmup")

	elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		push_error("[LoadingScreen] Threaded load failed! Falling back to direct load.")
		get_tree().change_scene_to_file(target_scene_path)


func _start_shader_warmup() -> void:
	_pb("LS load_threaded_get (finalize packed scene)")
	_packed_scene = ResourceLoader.load_threaded_get(target_scene_path)
	_pe("LS load_threaded_get (finalize packed scene)")
	if not _packed_scene:
		get_tree().change_scene_to_file(target_scene_path)
		return

	await _perform_staggered_warmup()

	_warmup_done = true
	_state = State.FINALIZING
	_pm("LS: warmup done")
	if status_label:
		status_label.text = "DECONTAMINATION PROTOCOL READY"


func _perform_staggered_warmup() -> void:
	if not is_instance_valid(warmup_viewport) or not is_instance_valid(warmup_container):
		await get_tree().process_frame
		return

	var unique_materials: Dictionary = {}

	# 1. Collect real materials from the packed scene
	if _packed_scene:
		_pb("LS 1a instantiate whole world just to collect materials")
		var temp_instance: Node = _packed_scene.instantiate()
		_pe("LS 1a instantiate whole world just to collect materials")
		_pb("LS 1b walk nodes + collect materials")
		_collect_materials_from_node(temp_instance, unique_materials)
		_pe("LS 1b walk nodes + collect materials")
		_pb("LS 1c free temp world instance")
		temp_instance.free()
		_pe("LS 1c free temp world instance")

	# Fallback materials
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

	# Pre-load world.exr lightmap atlas texture into VRAM
	if ResourceLoader.exists("res://world/world.exr"):
		_pb("LS 3 load world.exr")
		var _lm_tex = load("res://world/world.exr")
		_pe("LS 3 load world.exr")

	# 2. STAGGERED BATCHED MATERIAL WARMUP (3-4 materials per frame)
	# Spreads OpenGL driver shader compilation across multiple frames,
	# pumping the OS window event queue continuously. Never freezes Windows!
	var quad_mesh := QuadMesh.new()
	quad_mesh.size = Vector2(0.2, 0.2)

	var warmup_lmgi := LightmapGI.new()
	warmup_container.add_child(warmup_lmgi)

	var mat_list: Array = unique_materials.keys()
	var total_mats: int = mat_list.size()
	var current_quads: Array[MeshInstance3D] = []

	_pb("LS 2 staggered warmup (%d materials)" % total_mats)
	for i in range(total_mats):
		var mat = mat_list[i]
		if mat is Material:
			var mi := MeshInstance3D.new()
			mi.mesh = quad_mesh
			mi.material_override = mat
			mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
			var col: int = i % 4
			mi.position = Vector3((col - 1.5) * 0.25, 0.0, 0.0)
			warmup_container.add_child(mi)
			current_quads.append(mi)

		# Every 4 materials (or on the last material), draw a frame and pump OS events
		if (i % 4 == 3) or (i == total_mats - 1):
			await RenderingServer.frame_post_draw
			_target_progress = lerpf(75.0, 90.0, float(i + 1) / float(maxi(total_mats, 1)))
			if status_label:
				status_label.text = "COMPILING SHADER PIPELINES (%d / %d)..." % [i + 1, total_mats]
			# Clean up batch to keep viewport lightweight
			for q in current_quads:
				q.queue_free()
			current_quads.clear()

	_pe("LS 2 staggered warmup (%d materials)" % total_mats)

	# 3. WARM UP PARTICLES & PROXIMITY FADE (Real emitting state)
	_pb("LS 4 warm up GPU and CPU gas particles")
	if ResourceLoader.exists("res://material/vinadi_pressurized_gas_process_material.tres"):
		var part_mat = load("res://material/vinadi_pressurized_gas_process_material.tres")
		if part_mat:
			var particles := GPUParticles3D.new()
			particles.process_material = part_mat
			var part_quad := QuadMesh.new()
			part_quad.size = Vector2(0.5, 0.5)
			var part_visual_mat := StandardMaterial3D.new()
			part_visual_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			part_visual_mat.proximity_fade_enabled = true # Compiles depth-reading shader
			part_visual_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			part_quad.material = part_visual_mat
			particles.draw_pass_1 = part_quad
			particles.amount = 8
			particles.emitting = true
			warmup_container.add_child(particles)

	# CPUParticles3D soft billboard warmup
	var cpu_particles := CPUParticles3D.new()
	cpu_particles.amount = 8
	var cpu_quad := QuadMesh.new()
	var cpu_mat := StandardMaterial3D.new()
	cpu_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cpu_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	cpu_quad.material = cpu_mat
	cpu_particles.mesh = cpu_quad
	cpu_particles.emitting = true
	warmup_container.add_child(cpu_particles)

	# Render 2 frames with active particle emissions
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	_pe("LS 4 warm up GPU and CPU gas particles")

	# 4. FULL-SCREEN MAIN-VIEWPORT HINT_SCREEN_TEXTURE WARMUP
	# Crucial: Must be drawn on the MAIN VIEWPORT at native screen resolution (e.g. 1920x1080)
	# so Godot allocates the 7.0 MB screen copy backbuffer and compiles the screen-reading
	# lens shader NOW behind the loading screen, completely eliminating the mid-game freeze!
	_pb("LS 5 main-viewport screen texture & lens shader warmup")
	if ResourceLoader.exists("res://shaders/gasmask_lens.gdshader"):
		var lens_shader: Shader = load("res://shaders/gasmask_lens.gdshader")
		if lens_shader:
			var lens_rect := ColorRect.new()
			lens_rect.name = "WarmupLensOverlay"
			lens_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
			lens_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sm := ShaderMaterial.new()
			sm.shader = lens_shader
			sm.set_shader_parameter("lens_distortion", 0.12)
			lens_rect.material = sm
			lens_rect.modulate = Color(1, 1, 1, 0.01) # Invisible, but fully rendered!
			add_child(lens_rect)
			move_child(lens_rect, 1) # Render behind loading UI

			# Draw 2 full frames on the main viewport
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw

			lens_rect.queue_free()
	_pe("LS 5 main-viewport screen texture & lens shader warmup")

	_target_progress = 96.0
	print("[LoadingScreen] Staggered warmup complete. Real pipelines and screen buffer pre-warmed.")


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

	if fade_rect:
		fade_rect.visible = true
		var tw := create_tween()
		tw.tween_property(fade_rect, "modulate:a", 1.0, 0.2)
		await tw.finished

	_pm("LS: change_scene_to_packed (world instantiate happens right after)")
	get_tree().change_scene_to_packed(_packed_scene)
