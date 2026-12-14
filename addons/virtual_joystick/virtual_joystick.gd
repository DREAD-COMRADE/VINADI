class_name TouchVirtualJoystick
extends Control

## ==============================================================================
## CALL OF DUTY: MOBILE INSPIRED FIXED VIRTUAL JOYSTICK (Pure Black & White)
## - Ergonomic inward & elevated fixed visual ring (never drifts across screen)
## - Generous left-quadrant touch capture zone so left thumb never misses
## - Dynamic internal drag anchor: zero accidental initial lurch + instant
##   zero-dead-air direction reversals while keeping the visual ring 100% fixed
## - Minimalist pure-white forward Sprint chevron indicator above the ring
## ==============================================================================

@export var pressed_color := Color(1.0, 1.0, 1.0, 1.0)
@export_range(0, 100, 1) var deadzone_size: float = 5.0
@export_range(15, 200, 1) var clampzone_size: float = 44.0

## Generous left-thumb touch capture padding around the fixed ring (in canvas px)
@export var capture_pad_left: float = 110.0
@export var capture_pad_right: float = 110.0
@export var capture_pad_top: float = 75.0
@export var capture_pad_bottom: float = 85.0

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
var _drag_origin_global: Vector2 = Vector2.ZERO

@onready var _base: Control = $Base
@onready var _tip: Control = $Base/Tip
@onready var _sprint_chevron: Label = get_node_or_null("SprintChevron")
@onready var _default_color: Color = Color(1.0, 1.0, 1.0, 0.82)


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
		var st := event as InputEventScreenTouch
		if st.pressed:
			if _touch_index == -1 and _can_claim_touch(st.position):
				if visibility_mode == Visibility_mode.WHEN_TOUCHED:
					show()
				_touch_index = st.index
				# COD Mobile feel: if touched near the ring center, anchor right on the thumb
				# for zero unintended lurch; if tapped near the outer rim, allow an immediate directional nudge.
				var center: Vector2 = _get_base_center_global()
				var sc: float = _get_scale_x()
				var offset_from_center: Vector2 = st.position - center
				_drag_origin_global = center + offset_from_center.limit_length(20.0 * sc)
				if _tip:
					_tip.modulate = pressed_color
				_update_joystick(st.position)
				get_viewport().set_input_as_handled()
		elif st.index == _touch_index:
			_reset()
			if visibility_mode == Visibility_mode.WHEN_TOUCHED:
				hide()
			get_viewport().set_input_as_handled()

	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _touch_index:
			_update_joystick(sd.position)
			get_viewport().set_input_as_handled()


func _get_scale_x() -> float:
	if _base:
		return maxf(_base.get_global_transform_with_canvas().get_scale().x, 0.001)
	return maxf(get_global_transform_with_canvas().get_scale().x, 0.001)


func _get_capture_rect_global() -> Rect2:
	if not _base:
		return get_global_rect()
	var r := _base.get_global_rect()
	var sc := _get_scale_x()
	r.position.x -= capture_pad_left * sc
	r.position.y -= capture_pad_top * sc
	r.size.x += (capture_pad_left + capture_pad_right) * sc
	r.size.y += (capture_pad_top + capture_pad_bottom) * sc
	return r


func _can_claim_touch(point: Vector2) -> bool:
	return _get_capture_rect_global().has_point(point)


func _move_tip_offset(local_offset: Vector2) -> void:
	if not _base or not _tip:
		return
	_tip.position = (_base.size - _tip.size) * 0.5 + local_offset


func _center_tip() -> void:
	if _base and _tip:
		_tip.position = (_base.size - _tip.size) * 0.5


func _get_base_center_global() -> Vector2:
	var sc := _base.get_global_transform_with_canvas().get_scale()
	return _base.global_position + (_base.size * sc * 0.5)


func _update_joystick(touch_position: Vector2) -> void:
	if not _base or not _tip:
		return
	var scale_x := _get_scale_x()
	var local_vec := (touch_position - _drag_origin_global) / scale_x
	var dist := local_vec.length()
	var clamped_vec := local_vec.limit_length(clampzone_size)

	# COD Mobile dynamic internal anchor: if thumb slides beyond clampzone_size,
	# pull internal origin behind thumb so reversing direction responds instantaneously,
	# while keeping the visual _base ring 100% locked in place!
	if dist > clampzone_size:
		_drag_origin_global = touch_position - clamped_vec * scale_x

	_move_tip_offset(clamped_vec)

	if dist > deadzone_size:
		is_pressed = true
		var raw_ratio := (minf(dist, clampzone_size) - deadzone_size) / maxf(clampzone_size - deadzone_size, 1.0)
		var strength := clampf(raw_ratio * 1.4, 0.0, 1.0)
		output = local_vec.normalized() * strength
	else:
		is_pressed = false
		output = Vector2.ZERO

	if _sprint_chevron:
		var sprinting_fwd := is_pressed and output.length() >= 0.35 and output.y < -0.25
		_sprint_chevron.modulate.a = 1.0 if sprinting_fwd else 0.28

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
	if _sprint_chevron:
		_sprint_chevron.modulate.a = 0.28
	_center_tip()
	if use_input_actions:
		for action in [action_left, action_right, action_down, action_up]:
			if Input.is_action_pressed(action):
				Input.action_release(action)
