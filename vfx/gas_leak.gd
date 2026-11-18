@tool
class_name GasLeakVFX
extends Node3D

## ==============================================================================
## VINADI â€” PRESSURIZED GAS LEAK VFX & HAZARD CONTROLLER
## Fully tunable, high-performance GPU particle jet for pipes, valves, and ruptures.
## Features:
## - 8x8 flipbook smoke texture with dynamic expansion, damping, and turbulence
## - Active collision HazardArea detecting player presence
## - Continuous exposure-based gas mask durability degradation
## - Proximity-based damage: standing closer to the high-pressure nozzle deals more damage
## - Live-updates in the Godot 3D editor when adjusting properties!
## ==============================================================================

signal player_entered_gas(player: Node3D)
signal player_exited_gas(player: Node3D)

@export_group("Pressure & Jet Speed")
## Master pressure multiplier. Scales emission rate, velocity, and reach together.
@export_range(0.2, 5.0, 0.05) var pressure: float = 1.0:
	set(val):
		pressure = val
		_apply_parameters()

## Base exit velocity of the pressurized gas (m/s).
@export_range(2.0, 35.0, 0.5) var speed: float = 12.0:
	set(val):
		speed = val
		_apply_parameters()

## Cone angle in degrees. Smaller = tight needle jet; Larger = wide dispersion spray.
@export_range(2.0, 90.0, 1.0) var spread_angle: float = 18.0:
	set(val):
		spread_angle = val
		_apply_parameters()

## How long particles live before dissipating (seconds). Controls the length of the jet stream.
@export_range(0.2, 4.0, 0.05) var particle_lifetime: float = 1.0:
	set(val):
		particle_lifetime = val
		_apply_parameters()

## Density / number of active particles.
@export_range(10, 200, 5) var particle_amount: int = 40:
	set(val):
		particle_amount = val
		_apply_parameters()

@export_group("Appearance & Dissipation")
## Tint color and opacity of the gas.
@export var gas_color: Color = Color(0.76, 0.88, 0.72, 0.55):
	set(val):
		gas_color = val
		_apply_parameters()

## Radius of the leak nozzle or puncture orifice in meters.
@export_range(0.01, 0.5, 0.01) var nozzle_radius: float = 0.04:
	set(val):
		nozzle_radius = val
		_apply_parameters()

## Maximum puff size (meters) when fully expanded at the end of the plume.
@export_range(0.5, 6.0, 0.1) var max_expansion_scale: float = 2.4:
	set(val):
		max_expansion_scale = val
		_apply_parameters()

## Air resistance deceleration. Higher values slow down the gas faster as it pushes through air.
@export_range(0.0, 8.0, 0.1) var air_damping: float = 3.5:
	set(val):
		air_damping = val
		_apply_parameters()

## Atmospheric turbulence strength (GPU noise). Adds organic swirls and eddies.
@export_range(0.0, 3.0, 0.05) var turbulence_strength: float = 0.6:
	set(val):
		turbulence_strength = val
		_apply_parameters()

## Upward lift / buoyancy (gravity Y). Positive = gas rises; Negative = heavy gas sinks.
@export_range(-2.0, 4.0, 0.1) var buoyancy: float = 0.6:
	set(val):
		buoyancy = val
		_apply_parameters()

@export_group("Direction")
## Local direction the gas shoots out. Defaults to -Z (standard forward).
## Note: You can also simply rotate this node in the 3D scene!
@export var spray_direction: Vector3 = Vector3(0.0, 0.0, -1.0):
	set(val):
		spray_direction = val
		_apply_parameters()

## Toggle particle emission and hazard on/off.
@export var emitting: bool = true:
	set(val):
		emitting = val
		if _gpu_particles:
			_gpu_particles.emitting = emitting
		if _hazard_area:
			_hazard_area.monitoring = emitting


@export_group("LOD & Performance")
## Distance at which particles are disabled (meters). 0 = always on.
@export_range(0.0, 50.0, 1.0) var lod_disable_distance: float = 20.0:
	set(val):
		lod_disable_distance = val
		if _gpu_particles and lod_disable_distance > 0.0:
			_gpu_particles.visibility_range_end = lod_disable_distance
			_gpu_particles.visibility_range_end_margin = 2.0

@export_group("Collision Hazard & Mask Damage")
## Enable collision detection and player gas mask degradation.
@export var damage_enabled: bool = true

## How fast gas mask durability drains per second while standing inside this gas stream.
@export_range(1.0, 100.0, 1.0) var mask_damage_per_second: float = 20.0

## Multiplier applied to damage when standing close to the high-pressure nozzle orifice.
@export_range(1.0, 3.0, 0.1) var nozzle_damage_multiplier: float = 1.5

## Automatically calculate collision shape size from gas velocity, spread, and lifetime.
@export var auto_hazard_size: bool = true:
	set(val):
		auto_hazard_size = val
		_update_hazard_shape()

## Manual length of the hazard zone in front of the nozzle (meters).
@export_range(1.0, 20.0, 0.5) var hazard_length: float = 4.5:
	set(val):
		hazard_length = val
		_update_hazard_shape()

## Manual radius of the hazard zone (meters).
@export_range(0.2, 8.0, 0.1) var hazard_radius: float = 1.6:
	set(val):
		hazard_radius = val
		_update_hazard_shape()


# Internal nodes
var _gpu_particles: GPUParticles3D
var _process_material: ParticleProcessMaterial
var _quad_mesh: QuadMesh
var _hazard_area: Area3D
var _hazard_shape: CollisionShape3D

# Tracking players currently inside the gas volume
var _inside_players: Dictionary = {}


func _ready() -> void:
	_setup_system()
	_apply_parameters()


func _setup_system() -> void:
	# 1. Setup GPUParticles3D
	_gpu_particles = get_node_or_null("GasParticles") as GPUParticles3D
	if not _gpu_particles:
		for child in get_children():
			if child is GPUParticles3D:
				_gpu_particles = child
				break

	if not _gpu_particles:
		_gpu_particles = GPUParticles3D.new()
		_gpu_particles.name = "GasParticles"
		add_child(_gpu_particles)
		if Engine.is_editor_hint():
			_gpu_particles.owner = self

	# Reuse existing process material if available, or create one
	if _gpu_particles.process_material is ParticleProcessMaterial:
		_process_material = _gpu_particles.process_material as ParticleProcessMaterial
		if not _process_material.scale_curve or not _process_material.color_ramp:
			_setup_curves(_process_material)
	else:
		_process_material = ParticleProcessMaterial.new()
		_setup_curves(_process_material)
		_gpu_particles.process_material = _process_material

	# Setup Draw Pass 1 QuadMesh & Material
	if _gpu_particles.draw_pass_1 is QuadMesh:
		_quad_mesh = _gpu_particles.draw_pass_1 as QuadMesh
	else:
		_quad_mesh = QuadMesh.new()
		_gpu_particles.draw_pass_1 = _quad_mesh

	_setup_visual_material()

	# 2. Setup HazardArea (Area3D for collision and damage)
	_hazard_area = get_node_or_null("HazardArea") as Area3D
	if not _hazard_area:
		_hazard_area = Area3D.new()
		_hazard_area.name = "HazardArea"
		_hazard_area.collision_layer = 0
		_hazard_area.collision_mask = 0xFFFFFFFF
		_hazard_area.monitoring = emitting
		_hazard_area.monitorable = false
		add_child(_hazard_area)
		if Engine.is_editor_hint():
			_hazard_area.owner = self

	# Event-driven collision tracking replaces per-frame polling
	if not _hazard_area.body_entered.is_connected(_on_hazard_body_entered):
		_hazard_area.body_entered.connect(_on_hazard_body_entered)
	if not _hazard_area.body_exited.is_connected(_on_hazard_body_exited):
		_hazard_area.body_exited.connect(_on_hazard_body_exited)

	set_physics_process(false)

	# 3. Setup HazardShape (CollisionShape3D)
	_hazard_shape = _hazard_area.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if not _hazard_shape:
		_hazard_shape = CollisionShape3D.new()
		_hazard_shape.name = "CollisionShape3D"
		var cyl := CylinderShape3D.new()
		_hazard_shape.shape = cyl
		_hazard_area.add_child(_hazard_shape)
		if Engine.is_editor_hint():
			_hazard_shape.owner = self

	_update_hazard_shape()


func _setup_curves(mat: ParticleProcessMaterial) -> void:
	# 1. Scale curve: starts tight at nozzle (0.12), billows out to full scale (1.0)
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 0.12), 0.0, 2.0)
	scale_curve.add_point(Vector2(0.35, 0.65), 1.0, 0.8)
	scale_curve.add_point(Vector2(1.0, 1.0), 0.3, 0.0)

	var scale_tex := CurveTexture.new()
	scale_tex.curve = scale_curve
	mat.scale_curve = scale_tex

	# 2. Color / Alpha Ramp: quick smooth fade-in at nozzle, dense body, smooth fade to zero
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0.0))
	gradient.add_point(0.06, Color(1, 1, 1, 1.0))
	gradient.add_point(0.55, Color(1, 1, 1, 0.85))
	gradient.set_color(gradient.get_point_count() - 1, Color(1, 1, 1, 0.0))

	var grad_tex := GradientTexture1D.new()
	grad_tex.gradient = gradient
	mat.color_ramp = grad_tex


func _setup_visual_material() -> void:
	var mat: StandardMaterial3D = _gpu_particles.material_override as StandardMaterial3D
	if not mat:
		mat = StandardMaterial3D.new()
		_gpu_particles.material_override = mat

	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.proximity_fade_enabled = true
	mat.proximity_fade_distance = 0.35

	# Load 8x8 flipbook smoke texture
	var flipbook_path := "res://vfx/T_smoke_flipbook.png"
	if ResourceLoader.exists(flipbook_path):
		var tex := load(flipbook_path) as Texture2D
		mat.albedo_texture = tex
		mat.particles_anim_h_frames = 8
		mat.particles_anim_v_frames = 8
		mat.particles_anim_loop = false


func _get_effective_hazard_length() -> float:
	if auto_hazard_size:
		var effective_speed: float = speed * pressure
		return clampf(effective_speed * particle_lifetime * 0.32, 2.0, 15.0)
	return hazard_length


func _get_effective_hazard_radius() -> float:
	if auto_hazard_size:
		return clampf(max_expansion_scale * 0.75, 0.5, 6.0)
	return hazard_radius


func _update_hazard_shape() -> void:
	if not _hazard_shape or not (_hazard_shape.shape is CylinderShape3D):
		return

	var cyl: CylinderShape3D = _hazard_shape.shape as CylinderShape3D
	var h_len: float = _get_effective_hazard_length()
	var h_rad: float = _get_effective_hazard_radius()

	cyl.height = h_len
	cyl.radius = h_rad

	# Rotate cylinder 90 degrees around X so its height aligns with -Z (forward)
	_hazard_shape.transform = Transform3D.IDENTITY.rotated(Vector3.RIGHT, deg_to_rad(-90.0))
	_hazard_shape.position = Vector3(0.0, 0.0, -h_len * 0.5)


func _apply_parameters() -> void:
	if not is_node_ready():
		return
	if not _gpu_particles:
		_setup_system()
	if not _gpu_particles or not _process_material:
		return

	# Particles settings
	_gpu_particles.emitting = emitting
	_gpu_particles.amount = maxi(int(particle_amount * clampf(pressure, 0.4, 3.5)), 8)
	_gpu_particles.lifetime = maxf(particle_lifetime, 0.1)
	_gpu_particles.explosiveness = 0.0
	_gpu_particles.fixed_fps = 30

	if _hazard_area:
		_hazard_area.monitoring = emitting and damage_enabled

	# Process Material dynamics
	var dir := spray_direction.normalized()
	if dir.is_zero_approx():
		dir = Vector3(0, 0, -1)
	_process_material.direction = dir
	_process_material.spread = spread_angle

	var effective_speed := speed * pressure
	_process_material.initial_velocity_min = effective_speed * 0.75
	_process_material.initial_velocity_max = effective_speed * 1.15

	_process_material.damping_min = air_damping * 0.8
	_process_material.damping_max = air_damping * 1.25

	_process_material.gravity = Vector3(0.0, buoyancy, 0.0)
	_process_material.color = gas_color

	_process_material.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_process_material.emission_sphere_radius = maxf(nozzle_radius, 0.005)

	_process_material.angle_min = 0.0
	_process_material.angle_max = 360.0

	_process_material.anim_speed_min = 1.0
	_process_material.anim_speed_max = 1.0

	# GPU Turbulence
	_process_material.turbulence_enabled = turbulence_strength > 0.01
	if _process_material.turbulence_enabled:
		_process_material.turbulence_noise_strength = turbulence_strength
		_process_material.turbulence_noise_scale = 2.5
		_process_material.turbulence_noise_speed = Vector3(0.6, 0.6, 0.6)

	# QuadMesh expansion size
	if _quad_mesh:
		_quad_mesh.size = Vector2(max_expansion_scale, max_expansion_scale)

	# LOD: disable particles beyond lod_disable_distance
	if lod_disable_distance > 0.0:
		_gpu_particles.visibility_range_end = lod_disable_distance
		_gpu_particles.visibility_range_end_margin = 2.0

	# Update collision shape
	_update_hazard_shape()


func _on_hazard_body_entered(body: Node3D) -> void:
	if _is_player(body):
		_inside_players[body] = true
		player_entered_gas.emit(body)
		if damage_enabled and emitting and not Engine.is_editor_hint():
			set_physics_process(true)


func _on_hazard_body_exited(body: Node3D) -> void:
	if _inside_players.has(body):
		_inside_players.erase(body)
		if is_instance_valid(body):
			player_exited_gas.emit(body)
		if _inside_players.is_empty():
			set_physics_process(false)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint() or not damage_enabled or not emitting:
		set_physics_process(false)
		return

	if _inside_players.is_empty():
		set_physics_process(false)
		return

	# Apply continuous exposure damage to players currently inside
	for p in _inside_players.keys():
		if not is_instance_valid(p):
			_inside_players.erase(p)
			continue
		_apply_gas_damage(p, delta)

	if _inside_players.is_empty():
		set_physics_process(false)


func _apply_gas_damage(player: Node, delta: float) -> void:
	if not is_instance_valid(player) or not player.has_method("damage_gas_mask"):
		return

	# Proximity factor: closer to nozzle = more concentrated, pressurized gas
	var dist: float = global_position.distance_to(player.global_position)
	var max_reach: float = _get_effective_hazard_length()
	var proximity_ratio: float = 1.0 - clampf(dist / maxf(max_reach, 1.0), 0.0, 1.0)
	var multiplier: float = lerpf(1.0, nozzle_damage_multiplier, proximity_ratio)

	var damage: float = mask_damage_per_second * multiplier * delta
	player.call("damage_gas_mask", damage)


func _is_player(body: Node) -> bool:
	if not is_instance_valid(body):
		return false
	if body.is_in_group("player"):
		return true
	if body.has_method("damage_gas_mask"):
		return true
	if body.name == "Player":
		return true
	if body.get_parent() and body.get_parent().is_in_group("player"):
		return true
	return false
