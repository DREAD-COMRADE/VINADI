class_name TouchVirtualJoystick
extends Control

## ==============================================================================
## FIXED VIRTUAL JOYSTICK FOR VINADI (Adapted from MarcoFazioRandom)
## Strictly locked to bottom-left in FIXED mode with resolution-independent
## centering, forgiving grab radius, and snappy full-speed directional response.
## ==============================================================================

@export var pressed_color := Color(1.0, 1.0, 1.0, 1.0)
@export_range(0, 200, 1) var deadzone_size: float = 6.0
@export_range(10, 300, 1) var clampzone_size: float = 48.0
## Multiplier on base radius for forgiving thumb grab in FIXED mode
@export_range(1.0, 2.0, 0.05) var grab_radius_multiplier: float = 1.45

enum Joystick_mode {
	FIXED,
	DYNAMIC,
	FOLLOWING
}

@export var joystick_mode := Joystick_mode.FIXED

enum Visibility_mode {
	ALWAYS,
	TOUCHSCREEN_ONLY,
	WHEN_TOUCHED
}

@export var visibility_mode := Visibility_mode.ALWAYS
@export var use_input_actions := true

@export var action_left := "move_left"
@export var action_right := "move_right"
@export var action_up := "move_forward"
@export var action_down := "move_back"

var is_pressed := false
var output := Vector2.ZERO

var _touch_index: int = -1

@onready var _base: Control = $Base
@onready var _tip: Control = $Base/Tip
@onready var _default_color: Color = Color(1.0, 1.0, 1.0, 0.78)


func _ready() -> void:
	if _tip:
		_default_color = _tip.modulate

	if not DisplayServer.is_touchscreen_available() and visibility_mode == Visibility_mode.TOUCHSCREEN_ONLY:
		hide()

	if visibility_mode == Visibility_mode.WHEN_TOUCHED:
		hide()

	call_deferred("_reset")


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		if _touch_index != -1 or is_pressed:
			_reset()
	elif what == NOTIFICATION_RESIZED:
		if _touch_index == -1:
			_center_tip()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return

	if event is InputEventScreenTouch:
		if event.pressed:
			if _touch_index == -1 and _can_claim_touch(event.position):
				if joystick_mode == Joystick_mode.DYNAMIC or joystick_mode == Joystick_mode.FOLLOWING:
					_move_base(event.position)
				if visibility_mode == Visibility_mode.WHEN_TOUCHED:
					show()
				_touch_index = event.index
				if _tip:
					_tip.modulate = pressed_color
				_update_joystick(event.position)
				get_viewport().set_input_as_handled()
		elif event.index == _touch_index:
			_reset()
			if visibility_mode == Visibility_mode.WHEN_TOUCHED:
				hide()
			get_viewport().set_input_as_handled()

	elif event is InputEventScreenDrag:
		if event.index == _touch_index:
			_update_joystick(event.position)
			get_viewport().set_input_as_handled()


func _can_claim_touch(point: Vector2) -> bool:
	if joystick_mode == Joystick_mode.FIXED:
		return _is_point_inside_base(point, grab_radius_multiplier)
	return _is_point_inside_joystick_area(point)


func _move_base(new_position: Vector2) -> void:
	if not _base:
		return
	_base.global_position = new_position - (_base.size * 0.5) * get_global_transform_with_canvas().get_scale()


func _move_tip_offset(local_offset: Vector2) -> void:
	if not _base or not _tip:
		return
	_tip.position = (_base.size - _tip.size) * 0.5 + local_offset


func _center_tip() -> void:
	if _base and _tip:
		_tip.position = (_base.size - _tip.size) * 0.5


func _is_point_inside_joystick_area(point: Vector2) -> bool:
	var sc := get_global_transform_with_canvas().get_scale()
	var x: bool = point.x >= global_position.x and point.x <= global_position.x + (size.x * sc.x)
	var y: bool = point.y >= global_position.y and point.y <= global_position.y + (size.y * sc.y)
	return x and y


func _get_base_center_global() -> Vector2:
	var sc := _base.get_global_transform_with_canvas().get_scale()
	return _base.global_position + (_base.size * sc * 0.5)


func _is_point_inside_base(point: Vector2, mult: float = 1.0) -> bool:
	if not _base:
		return false
	var sc := _base.get_global_transform_with_canvas().get_scale()
	var radius: float = (_base.size.x * sc.x * 0.5) * mult
	var center := _get_base_center_global()
	return (point - center).length_squared() <= radius * radius


func _update_joystick(touch_position: Vector2) -> void:
	if not _base or not _tip:
		return
	var sc := _base.get_global_transform_with_canvas().get_scale()
	var scale_x := maxf(sc.x, 0.001)
	var center := _get_base_center_global()
	# Convert screen delta into local unscaled base coordinates
	var local_vec := (touch_position - center) / scale_x
	var dist := local_vec.length()
	var clamped_vec := local_vec.limit_length(clampzone_size)

	if joystick_mode == Joystick_mode.FOLLOWING and dist > clampzone_size:
		_move_base(touch_position - clamped_vec * scale_x)

	_move_tip_offset(clamped_vec)

	if dist > deadzone_size:
		is_pressed = true
		var raw_ratio := (minf(dist, clampzone_size) - deadzone_size) / maxf(clampzone_size - deadzone_size, 1.0)
		# Snappy response curve so moderate thumb push gives crisp 100% movement speed
		var strength := clampf(raw_ratio * 1.35, 0.0, 1.0)
		output = local_vec.normalized() * strength
	else:
		is_pressed = false
		output = Vector2.ZERO

	if use_input_actions:
		if output.x >= 0.0 and Input.is_action_pressed(action_left):
			Input.action_release(action_left)
		if output.x <= 0.0 and Input.is_action_pressed(action_right):
			Input.action_release(action_right)
		if output.y >= 0.0 and Input.is_action_pressed(action_up):
			Input.action_release(action_up)
		if output.y <= 0.0 and Input.is_action_pressed(action_down):
			Input.action_release(action_down)

		if output.x < 0.0:
			Input.action_press(action_left, -output.x)
		if output.x > 0.0:
			Input.action_press(action_right, output.x)
		if output.y < 0.0:
			Input.action_press(action_up, -output.y)
		if output.y > 0.0:
			Input.action_press(action_down, output.y)


func _reset() -> void:
	is_pressed = false
	output = Vector2.ZERO
	_touch_index = -1
	if _tip:
		_tip.modulate = _default_color
	_center_tip()
	if use_input_actions:
		for action in [action_left, action_right, action_down, action_up]:
			if Input.is_action_pressed(action):
				Input.action_release(action)
