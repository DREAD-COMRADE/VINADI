extends CharacterBody3D

const TouchHelper = preload("res://core/touch_helper.gd")

# ==============================================================================
# VINADI – FPP CHARACTER CONTROLLER
# Movements: Walk · Sprint · Boost Sprint · Jump (with sprint-jump boost) · Crouch · Slide
#
# All values are @exported — fully tunable in the Godot inspector.
# All input actions are defined in project.godot and will be rebindable
# by the player via a key-binding menu (built in a later milestone).
# ==============================================================================

# ── Movement ──────────────────────────────────────────────────────────────────
@export_group("Movement")
@export var walk_speed:            float = 4.5
@export var sprint_speed:          float = 9.0
@export var crouch_speed:          float = 2.2
@export var acceleration:          float = 8.0
@export var friction:              float = 6.0
@export var air_control:           float = 0.85

# ── Jump ──────────────────────────────────────────────────────────────────────
@export_group("Jump")
## Base upward impulse when jumping
@export var jump_velocity:         float = 6.5
## Extra height added when sprint-jumping
@export var sprint_jump_bonus:     float = 1.4
## Extra horizontal forward speed injected when sprint-jumping
@export var sprint_jump_h_boost:   float = 2.5
## Seconds before the player can jump again
@export var jump_cooldown:         float = 0.4

# ── Boost ─────────────────────────────────────────────────────────────────────
@export_group("Boost")
## Movement speed while boost is active
@export var boost_speed: float = 12.0
## Maximum boost energy
@export var boost_energy_max: float = 100.0
## Energy consumed per second while boosting
@export var boost_energy_drain: float = 45.0
## Minimum energy required to activate boost
@export var boost_min_energy: float = 20.0
## Speed multiplier applied to slide entry speed when coming out of boost
@export_range(1.0, 1.5, 0.01) var boost_slide_multiplier: float = 1.08

@export_subgroup("Dynamic Regeneration")
## Enable dynamic regeneration (slower when empty, faster when near full)
@export var boost_dynamic_regen: bool = true
## Regeneration rate (energy/sec) when tank is at 0% (slower recovery after full drain)
@export var boost_energy_regen_empty: float = 15.0
## Regeneration rate (energy/sec) when tank is near 100% (faster recovery for short bursts)
@export var boost_energy_regen_full: float = 42.0
## Curve shaping: 1.0 = linear. Values > 1.0 keep regen slow for longer after deep drain.
@export_range(0.5, 3.0, 0.1) var boost_regen_curve_exp: float = 1.0
## Fallback flat regeneration rate (used if boost_dynamic_regen is unchecked)
@export var boost_energy_regen: float = 30.0

@export_subgroup("Delays & Exhaustion Penalty")
## Normal delay before energy recovers after releasing boost
@export var boost_recovery_delay: float = 0.6
## Normal lockout cooldown before boost can be activated again
@export var boost_cooldown: float = 0.8
## Recovery delay applied ONLY when player drains energy completely to 0%
@export var boost_exhausted_delay: float = 1.4
## Lockout cooldown applied ONLY when player drains energy completely to 0%
@export var boost_exhausted_cooldown: float = 1.6

# ── Slide ─────────────────────────────────────────────────────────────────────
@export_group("Slide")
## Minimum horizontal speed required to start a slide
@export var slide_min_speed:       float = 5.0
## Maximum speed allowed when entering a slide
@export var slide_max_entry_speed: float = 15.0
## How fast the slide decelerates
@export var slide_friction:        float = 5.0
## Slide cancels automatically when speed falls below this
@export var slide_end_speed:       float = 1.8
## Hard cap on slide duration (seconds)
@export var slide_max_duration:    float = 1.2
## Delay before another slide can begin
@export var slide_cooldown:        float = 0.9

# ── Physics ───────────────────────────────────────────────────────────────────
@export_group("Physics")
@export var gravity:               float = 22.0

# ── Capsule heights ───────────────────────────────────────────────────────────
@export_group("Capsule Heights")
@export var stand_height:          float = 1.8
@export var crouch_height:         float = 1.0
@export var slide_height:          float = 0.70
@export var height_toggle_speed:   float = 10.0

# ── Camera / Mouse ────────────────────────────────────────────────────────────
@export_group("Camera")
@export var mouse_sensitivity:     float = 0.002
@export var touch_sensitivity:     float = 0.0042
@export var touch_pitch_ratio:     float = 0.58

# ── Camera Bob ────────────────────────────────────────────────────────────────
@export_group("Camera Bob")
@export var bob_frequency:         float = 2.4
@export var bob_amplitude:         float = 0.03
@export var dip_recovery_speed:    float = 4.5

# ── Viewmodel sway (read by WeaponHolder if present) ─────────────────────────
@export_group("Viewmodel Sway")
@export var sway_amount:           float = 0.0015
@export var sway_smooth:           float = 10.0

# ==============================================================================
# NODE REFERENCES
# ==============================================================================
@onready var head:            Node3D            = %Head
@onready var camera:          Camera3D          = %Camera3D
@onready var collision_shape: CollisionShape3D  = %CollisionShape3D

# ==============================================================================
# INTERNAL STATE
# ==============================================================================
enum MovementState { WALK, CROUCH, SLIDE }
var movement_state: MovementState = MovementState.WALK

var is_sprinting:     bool    = false
var jump_timer:       float   = 0.0

# Slide state
var slide_timer:           float   = 0.0
var slide_direction:       Vector3 = Vector3.ZERO
var slide_cooldown_timer:  float   = 0.0
var slide_entry_speed:     float   = 0.0

# Boost state
var is_boosting:           bool    = false
var boost_energy:          float   = 100.0
var boost_cooldown_timer:  float   = 0.0
var boost_recovery_timer:  float   = 0.0

# Camera
var bob_time:            float = 0.0
var landing_dip_offset:  float = 0.0

# Exposed so a WeaponHolder / viewmodel node can read this each frame
var mouse_input:         Vector2 = Vector2.ZERO

# Ground protection & anti-clip state
var _ground_ray: RayCast3D = null
var _last_valid_ground_pos: Vector3 = Vector3.ZERO
var _has_valid_ground: bool = false
var _air_frames: int = 0

# Health
var health:     float = 100.0
var max_health: float = 100.0

# Gas Mask
@export_group("Gas Mask")
@export var gas_mask_durability: float = 100.0
@export var max_gas_mask_durability: float = 100.0


var is_riding_trolley: bool = false


# Controls state
var controls_enabled: bool = true


func disable_controls() -> void:
	controls_enabled = false
	velocity = Vector3.ZERO


func enable_controls() -> void:
	controls_enabled = true


func is_control_disabled() -> bool:
	if not controls_enabled:
		return true
	var guis := get_tree().get_nodes_in_group("game_ui")
	if guis.size() > 0:
		var g = guis[0]
		if bool(g.get("game_ended")) or bool(g.get("is_paused")):
			return true
	return false


# ==============================================================================
# _READY
# ==============================================================================
func _ready() -> void:
	add_to_group("player")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if TouchHelper.is_touch_active() else Input.MOUSE_MODE_CAPTURED

	# Enhanced collision safe margin prevents tunneling through thin 1mm floor geometry
	safe_margin         = 0.05
	floor_snap_length   = 0.5
	floor_stop_on_slope = true
	floor_constant_speed = true
	floor_max_angle     = deg_to_rad(60.0)
	max_slides          = 6
	boost_energy        = boost_energy_max

	# Ensure capsule shape is unique to this instance to prevent resource mutation side-effects
	if collision_shape and collision_shape.shape:
		collision_shape.shape = collision_shape.shape.duplicate()

	# Create downward ground probe ray for seamless seam-bridging and zero-lag floor locking
	_ground_ray = RayCast3D.new()
	_ground_ray.name = "GroundProbe"
	_ground_ray.target_position = Vector3(0.0, -0.45, 0.0)
	_ground_ray.collision_mask = 1
	_ground_ray.exclude_parent = true
	_ground_ray.enabled = true
	add_child(_ground_ray)

	_last_valid_ground_pos = global_position


# ==============================================================================
# INPUT  (mouse-look + touch-look + one-shot actions)
# ==============================================================================
func apply_touch_look(relative: Vector2) -> void:
	if is_control_disabled():
		return
	var clamped_rel := relative.limit_length(100.0)
	mouse_input = clamped_rel
	rotate_y(-clamped_rel.x * touch_sensitivity)
	head.rotate_x(-clamped_rel.y * touch_sensitivity * touch_pitch_ratio)
	head.rotation.x = clamp(head.rotation.x, deg_to_rad(-80), deg_to_rad(80))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		TouchHelper.notify_screen_touch()
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	if is_control_disabled():
		return

	if TouchHelper.is_touch_active():
		return

	# ── Mouse look ────────────────────────────────────────────────────────────
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_input = event.relative
		rotate_y(-event.relative.x * mouse_sensitivity)
		head.rotate_x(-event.relative.y * mouse_sensitivity)
		head.rotation.x = clamp(head.rotation.x, deg_to_rad(-80), deg_to_rad(80))

	# ── Re-capture cursor on click (only when game is actively running) ───────
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and \
				Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			var can_recapture: bool = true
			if get_tree().paused or is_control_disabled():
				can_recapture = false
			if can_recapture:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				get_viewport().set_input_as_handled()


# ==============================================================================
# PHYSICS LOOP
# ==============================================================================
func _physics_process(delta: float) -> void:
	if is_riding_trolley:
		velocity = Vector3.ZERO
		return
	if is_control_disabled():
		_handle_gravity(delta)
		velocity.x = move_toward(velocity.x, 0.0, friction * 5.0 * delta)
		velocity.z = move_toward(velocity.z, 0.0, friction * 5.0 * delta)
		move_and_slide()
		_post_move_ground_check(delta)
		return

	if jump_timer > 0.0:
		jump_timer -= delta

	_tick_movement_resources(delta)
	_handle_gravity(delta)
	_handle_crouch_slide(delta)
	_handle_jump()
	_handle_movement(delta)
	_handle_camera(delta)
	_post_move_ground_check(delta)

	if is_riding_trolley:
		velocity = Vector3.ZERO
		return


# ==============================================================================
# MOVEMENT RESOURCE TICK  (boost energy + cooldown timers)
# ==============================================================================
func _tick_movement_resources(delta: float) -> void:
	boost_cooldown_timer = maxf(boost_cooldown_timer - delta, 0.0)
	slide_cooldown_timer = maxf(slide_cooldown_timer - delta, 0.0)

	if not is_boosting:
		boost_recovery_timer = maxf(boost_recovery_timer - delta, 0.0)

		if boost_recovery_timer <= 0.0 and boost_cooldown_timer <= 0.0:
			var current_regen: float = boost_energy_regen
			if boost_dynamic_regen:
				var ratio := clampf(boost_energy / maxf(boost_energy_max, 0.001), 0.0, 1.0)
				if boost_regen_curve_exp != 1.0:
					ratio = pow(ratio, boost_regen_curve_exp)
				current_regen = lerpf(boost_energy_regen_empty, boost_energy_regen_full, ratio)

			boost_energy = minf(
				boost_energy + current_regen * delta,
				boost_energy_max
			)


# ==============================================================================
# GRAVITY
# ==============================================================================
func _handle_gravity(delta: float) -> void:
	if not is_on_floor():
		# Terminal fall velocity cap prevents huge physics penetration on frame drops
		velocity.y = maxf(velocity.y - gravity * delta, -30.0)
	else:
		if velocity.y <= 0.0:
			velocity.y = -0.5


# ==============================================================================
# CROUCH & SLIDE state machine
# ==============================================================================
func _handle_crouch_slide(delta: float) -> void:
	var crouch_just_pressed := Input.is_action_just_pressed("crouch")
	var crouch_held         := Input.is_action_pressed("crouch")

	# ── Try to START a slide (cooldown guard prevents spam) ───────────────────
	if crouch_just_pressed \
	and is_on_floor() \
	and movement_state != MovementState.SLIDE \
	and slide_cooldown_timer <= 0.0:

		var h_speed := Vector3(velocity.x, 0.0, velocity.z).length()
		if h_speed >= slide_min_speed:
			_begin_slide()
			return

	# ── MAINTAIN / END active slide ───────────────────────────────────────────
	if movement_state == MovementState.SLIDE:
		slide_timer += delta
		var h_speed  := Vector3(velocity.x, 0.0, velocity.z).length()

		if slide_timer >= slide_max_duration \
		or h_speed < slide_end_speed \
		or not crouch_held:
			_end_slide()
		return

	# ── NORMAL CROUCH ─────────────────────────────────────────────────────────
	if is_on_floor():
		if crouch_held:
			if movement_state != MovementState.CROUCH:
				movement_state = MovementState.CROUCH
				_snap_capsule_height(crouch_height)
		else:
			if movement_state == MovementState.CROUCH and _can_stand():
				movement_state = MovementState.WALK
				_snap_capsule_height(stand_height)
	else:
		if crouch_held and movement_state != MovementState.CROUCH:
			movement_state = MovementState.CROUCH
			_snap_capsule_height(crouch_height)
		elif not crouch_held and movement_state == MovementState.CROUCH and _can_stand():
			movement_state = MovementState.WALK
			_snap_capsule_height(stand_height)


func _begin_slide() -> void:
	var h_vel := Vector3(velocity.x, 0.0, velocity.z)
	var current_speed := h_vel.length()

	if current_speed < slide_min_speed:
		return

	var entered_with_boost := is_boosting

	movement_state = MovementState.SLIDE
	slide_timer    = 0.0

	slide_direction   = h_vel.normalized()
	slide_entry_speed = current_speed

	# Small, controlled bonus for a boost-assisted slide entry.
	if entered_with_boost:
		slide_entry_speed *= boost_slide_multiplier

	slide_entry_speed = minf(slide_entry_speed, slide_max_entry_speed)

	velocity.x = slide_direction.x * slide_entry_speed
	velocity.z = slide_direction.z * slide_entry_speed

	# Boost ends when the player commits to the slide.
	if is_boosting:
		_stop_boost()

	_snap_capsule_height(slide_height)


func _end_slide() -> void:
	slide_cooldown_timer = slide_cooldown

	if _can_stand():
		movement_state = MovementState.WALK
		_snap_capsule_height(stand_height)
	else:
		movement_state = MovementState.CROUCH
		_snap_capsule_height(crouch_height)


# ==============================================================================
# BOOST
# ==============================================================================
func _start_boost() -> void:
	if boost_energy < boost_min_energy:
		return
	if boost_cooldown_timer > 0.0:
		return
	is_boosting = true


func _stop_boost() -> void:
	if not is_boosting:
		return
	is_boosting = false

	var is_empty: bool = boost_energy <= 0.001
	if is_empty:
		boost_cooldown_timer = boost_exhausted_cooldown
		boost_recovery_timer = boost_exhausted_delay
	else:
		boost_cooldown_timer = boost_cooldown
		boost_recovery_timer = boost_recovery_delay


func _update_boost(delta: float, can_boost: bool) -> void:
	if can_boost and not is_boosting:
		_start_boost()

	if is_boosting:
		if not can_boost or boost_energy <= 0.0:
			_stop_boost()
			return

		boost_energy = maxf(
			boost_energy - boost_energy_drain * delta,
			0.0
		)

		if boost_energy <= 0.0:
			_stop_boost()


# ==============================================================================
# JUMP  (sprint-jump gives extra height + forward horizontal burst)
# ==============================================================================
func _handle_jump() -> void:
	if not Input.is_action_just_pressed("jump"):
		return
	if not is_on_floor() or jump_timer > 0.0:
		return

	if movement_state == MovementState.SLIDE:
		_end_slide()
		return

	if movement_state == MovementState.CROUCH and not _can_stand():
		return

	is_sprinting = Input.is_action_pressed("sprint")

	if is_sprinting:
		velocity.y       = jump_velocity + sprint_jump_bonus
		var fwd           = -transform.basis.z.normalized()
		velocity.x       += fwd.x * sprint_jump_h_boost
		velocity.z       += fwd.z * sprint_jump_h_boost
	else:
		velocity.y = jump_velocity

	jump_timer = jump_cooldown

	if movement_state == MovementState.CROUCH:
		movement_state = MovementState.WALK
		_snap_capsule_height(stand_height)


# ==============================================================================
# MOVEMENT  (walk / sprint / boost / slide)
# ==============================================================================
func _handle_movement(delta: float) -> void:
	var input_dir := Input.get_vector("move_left", "move_right", "move_forward", "move_back")

	# ── SLIDING: only decelerate; player cannot steer ─────────────────────────
	if movement_state == MovementState.SLIDE:
		var slide_vel := Vector3(velocity.x, 0.0, velocity.z)
		slide_vel      = slide_vel.move_toward(Vector3.ZERO, slide_friction * delta)
		velocity.x     = slide_vel.x
		velocity.z     = slide_vel.z
		move_and_slide()
		return

	# ── NORMAL / CROUCHED MOVEMENT ────────────────────────────────────────────
	var current_speed: float = walk_speed

	match movement_state:
		MovementState.CROUCH:
			current_speed = crouch_speed
			is_sprinting  = false
			_stop_boost()

		_:
			is_sprinting = (
				Input.is_action_pressed("sprint")
				and is_on_floor()
				and input_dir != Vector2.ZERO
			)
			current_speed = sprint_speed if is_sprinting else walk_speed

	# ── BOOST ─────────────────────────────────────────────────────────────────
	var boost_input := Input.is_action_pressed("boost")

	var can_boost := (
		boost_input
		and is_sprinting
		and movement_state == MovementState.WALK
	)

	_update_boost(delta, can_boost)

	if is_boosting:
		current_speed = boost_speed

	# ── APPLY MOVEMENT ────────────────────────────────────────────────────────
	var direction := (
		transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)
	).normalized()

	var target_vel := direction * current_speed
	var h_vel      := Vector3(velocity.x, 0.0, velocity.z)

	if direction.length() > 0.0:
		var accel := acceleration if is_on_floor() else acceleration * air_control
		h_vel = h_vel.move_toward(target_vel, accel * current_speed * delta)
	else:
		if is_on_floor():
			h_vel = h_vel.move_toward(Vector3.ZERO, friction * walk_speed * delta)
		else:
			h_vel = h_vel.move_toward(Vector3.ZERO, 0.5 * delta)

	velocity.x = h_vel.x
	velocity.z = h_vel.z
	move_and_slide()


# ==============================================================================
# CAMERA  (head position by state + bob + landing dip)
# ==============================================================================
func _handle_camera(delta: float) -> void:
	var target_head_y: float = match_head_y()
	head.position.y = move_toward(head.position.y, target_head_y, height_toggle_speed * delta)

	landing_dip_offset = move_toward(landing_dip_offset, 0.0, dip_recovery_speed * delta)

	var h_speed := Vector3(velocity.x, 0.0, velocity.z).length()
	if is_on_floor() and h_speed > 0.1 and movement_state != MovementState.SLIDE:
		bob_time += delta * h_speed * bob_frequency
		camera.position.y = sin(bob_time) * bob_amplitude - landing_dip_offset
		camera.position.x = cos(bob_time * 0.5) * bob_amplitude * 0.5
	else:
		bob_time = 0.0
		camera.position.y = move_toward(camera.position.y, -landing_dip_offset, delta * 3.0)
		camera.position.x = move_toward(camera.position.x,  0.0,                delta * 3.0)


func match_head_y() -> float:
	match movement_state:
		MovementState.CROUCH: return 0.4
		MovementState.SLIDE:  return 0.15
		_:                    return 0.8


# ==============================================================================
# HELPERS
# ==============================================================================
## Returns true if there is enough vertical clearance to stand.
func _can_stand() -> bool:
	var test_shape: CapsuleShape3D = collision_shape.shape.duplicate()
	test_shape.height = stand_height

	var params          := PhysicsShapeQueryParameters3D.new()
	params.shape         = test_shape
	params.exclude       = [self]

	var bottom_y: float  = collision_shape.global_position.y - collision_shape.shape.height * 0.5
	var center_y: float  = bottom_y + stand_height * 0.5 + 0.05
	params.transform     = collision_shape.global_transform
	params.transform.origin.y = center_y

	return get_world_3d().direct_space_state.intersect_shape(params).is_empty()


## Instantly set the capsule to the new height while keeping the base planted.
func _snap_capsule_height(new_height: float) -> void:
	if not collision_shape or not collision_shape.shape:
		return
	collision_shape.shape.height = new_height
	collision_shape.position.y   = new_height * 0.5

	# When expanding height while on floor, ensure feet do not penetrate downward into thin colliders
	if is_on_floor() and is_instance_valid(_ground_ray) and _ground_ray.is_colliding():
		var ground_y := _ground_ray.get_collision_point().y
		if global_position.y < ground_y:
			global_position.y = ground_y


## Post-movement grounding validation, seam-bridging, and anti-clip recovery.
## Guarantees the player cannot slip through 1mm modular seams or punch through thin geometry.
func _post_move_ground_check(_delta: float) -> void:
	# If player is jumping upwards, allow natural ascent
	if velocity.y > 0.0:
		_air_frames += 1
		return

	if is_on_floor():
		_last_valid_ground_pos = global_position
		_has_valid_ground = true
		_air_frames = 0
		return

	_air_frames += 1

	# Seam bridging: if move_and_slide skipped over a 1mm seam, check if ground ray sees floor right below feet
	if is_instance_valid(_ground_ray) and _ground_ray.is_colliding():
		var hit_point: Vector3 = _ground_ray.get_collision_point()
		var hit_norm: Vector3 = _ground_ray.get_collision_normal()

		# Only snap if the surface is walkable (upward-facing, slope < 60 deg)
		if hit_norm.y >= 0.5:
			var foot_depth: float = global_position.y - hit_point.y
			# If feet are within 35cm above or up to 15cm below the surface
			if foot_depth >= -0.15 and foot_depth <= 0.35:
				global_position.y = hit_point.y
				if velocity.y < 0.0:
					velocity.y = 0.0
				_last_valid_ground_pos = global_position
				_has_valid_ground = true
				_air_frames = 0
				return

	# Anti-clip recovery: if player slipped through a seam (dropped > 1.8m in under 15 frames without jumping)
	if _has_valid_ground and _air_frames < 15 and jump_timer <= 0.0:
		var drop: float = _last_valid_ground_pos.y - global_position.y
		if drop > 1.8:
			print("[PlayerPhysics] Seam clip detected! Recovering to ground: ", _last_valid_ground_pos)
			global_position = _last_valid_ground_pos + Vector3(0.0, 0.05, 0.0)
			velocity.y = 0.0
			_air_frames = 0
			return

	# Void rescue: bottom of map facility is Y = -8.0; void starts at Y < -12.0
	if global_position.y < -12.0:
		if _has_valid_ground:
			print("[PlayerPhysics] Void fall detected! Recovering to last safe ground: ", _last_valid_ground_pos)
			global_position = _last_valid_ground_pos + Vector3(0.0, 0.1, 0.0)
			velocity = Vector3.ZERO
			_air_frames = 0


# ==============================================================================
# PUBLIC API  (callable by other game systems)
# ==============================================================================
func take_damage(_amount: float) -> void:
	return


## Reduce gas-mask durability when exposed to hazardous gas.
func damage_gas_mask(amount: float) -> void:
	var previous_durability: float = gas_mask_durability
	gas_mask_durability = clampf(
		gas_mask_durability - maxf(amount, 0.0),
		0.0,
		max_gas_mask_durability
	)
	if int(gas_mask_durability) != int(previous_durability) and (int(gas_mask_durability) % 5 == 0 or gas_mask_durability <= 0.0):
		print("[Player] Gas mask durability: %.1f / %.1f" % [
			gas_mask_durability,
			max_gas_mask_durability
		])


func get_gas_mask_durability() -> float:
	return gas_mask_durability


func heal(amount: float) -> void:
	health = min(health + amount, max_health)

## Query helpers – useful for animation controllers and game-logic nodes.
func is_sliding()       -> bool: return movement_state == MovementState.SLIDE
func is_crouching()     -> bool: return movement_state == MovementState.CROUCH
func is_running()       -> bool: return is_sprinting
func is_boost_active()  -> bool: return is_boosting
func get_boost_energy() -> float: return boost_energy
func get_boost_max_energy() -> float: return boost_energy_max
func get_boost_min_energy() -> float: return boost_min_energy
func get_boost_cooldown() -> float: return boost_cooldown_timer
func can_activate_boost() -> bool:
	return boost_energy >= boost_min_energy and boost_cooldown_timer <= 0.0
func get_current_boost_regen_rate() -> float:
	if not boost_dynamic_regen:
		return boost_energy_regen
	var ratio := clampf(boost_energy / maxf(boost_energy_max, 0.001), 0.0, 1.0)
	if boost_regen_curve_exp != 1.0:
		ratio = pow(ratio, boost_regen_curve_exp)
	return lerpf(boost_energy_regen_empty, boost_energy_regen_full, ratio)
