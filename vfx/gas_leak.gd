@tool
class_name GasLeakVFX
extends Node3D

## ==============================================================================
## VINADI — PRESSURIZED GAS LEAK VFX CONTROLLER
## Fully tunable, high-performance GPU particle jet for pipes, valves, and ruptures.
## Uses the 8x8 flipbook smoke texture with dynamic expansion, damping, and turbulence.
## Live-updates in the Godot 3D editor when adjusting properties!
## ==============================================================================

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
@export_range(0.2, 4.0, 0.05) var particle_lifetime: float = 1.3:
	set(val):
		particle_lifetime = val
		_apply_parameters()

## Density / number of active particles.
@export_range(10, 200, 5) var particle_amount: int = 65:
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
@export_range(0.0, 3.0, 0.05) var turbulence_strength: float = 0.9:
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

## Toggle particle emission on/off.
@export var emitting: bool = true:
	set(val):
		emitting = val
		if _gpu_particles:
			_gpu_particles.emitting = emitting


var _gpu_particles: GPUParticles3D
var _process_material: ParticleProcessMaterial
var _quad_mesh: QuadMesh


func _ready() -> void:
	_setup_system()
	_apply_parameters()


func _setup_system() -> void:
	# Find or create GPUParticles3D child
	_gpu_particles = get_node_or_null("GasParticles") as GPUParticles3D
	if not _gpu_particles:
		# Check if an existing child is GPUParticles3D (e.g. vfx_smoke in user's scene)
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
	_gpu_particles.fixed_fps = 60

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
