extends Control

const TouchHelper = preload("res://core/touch_helper.gd")

## ==============================================================================
## VINADI — PURE B&W MULTI-TOUCH MOBILE FPS CONTROLS
## - Fixed bottom-left Virtual Joystick (never drifts up the screen)
## - Automatic responsive sprint on normal joystick push (>= 38%)
## - Smooth multi-touch right-side camera freelook (including drag-while-holding pads)
## - Pure monochrome Black & White industrial action pads (JUMP, SLIDE/CROUCH,
##   BOOST, PAUSE, and context-sensitive SEAL AIRLOCK).
## ==============================================================================

const HIT_MARGIN: float = 14.0
const AUTO_SPRINT_THRESHOLD: float = 0.38

@onready var joystick: Control = %VirtualJoystick
@onready var pause_pad: PanelContainer = %PausePad
@onready var jump_pad: PanelContainer = %JumpPad
@onready var slide_pad: PanelContainer = %SlidePad
@onready var slide_label: Label = %SlideLabel
@onready var boost_pad: PanelContainer = %BoostPad
@onready var boost_fill_bar: ProgressBar = %BoostFillBar
@onready var interact_pad: PanelContainer = %InteractPad

var _game_ui: Node = null
var _player: CharacterBody3D = null
var _decon_chamber: Node = null

# Multi-touch finger tracking (-1 = unassigned)
var _look_touch_idx: int = -1
var _jump_touch_idx: int = -1
var _slide_touch_idx: int = -1
var _boost_touch_idx: int = -1

# Parkour states
var _slide_latched: bool = false
var _slide_latch_grace: float = 0.0
var _crouch_toggled: bool = false
var _sprint_driven_by_touch: bool = false
var _boost_auto_fwd: bool = false
var _interact_pulse: float = 0.0

# Pure Black & White Industrial Palette
const COL_PAD_IDLE := Color(0.02, 0.02, 0.02, 0.78)
const COL_PAD_ACTIVE := Color(0.26, 0.26, 0.26, 0.94)
const COL_BORDER_IDLE := Color(1.0, 1.0, 1.0, 0.72)
const COL_BORDER_ACTIVE := Color(1.0, 1.0, 1.0, 1.0)


func setup(game_ui_ref: Node) -> void:
	_game_ui = game_ui_ref


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_refresh_visibility()


func _exit_tree() -> void:
	_release_all_inputs()


func _is_gameplay_active() -> bool:
	if not is_instance_valid(_game_ui):
		var guis := get_tree().get_nodes_in_group("game_ui")
		if guis.size() > 0:
			_game_ui = guis[0]
	if is_instance_valid(_game_ui):
		if bool(_game_ui.get("game_ended")) or bool(_game_ui.get("is_paused")):
			return false
		if not bool(_game_ui.get("is_running")):
			return false
	if get_tree().paused:
		return false
	return true


func _get_player() -> CharacterBody3D:
	if not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group(&"player") as CharacterBody3D
	return _player


func _get_decon_chamber() -> Node:
	if not is_instance_valid(_decon_chamber):
		var list := get_tree().get_nodes_in_group("decon_chamber")
		if list.size() > 0:
			_decon_chamber = list[0]
	return _decon_chamber


func _refresh_visibility() -> void:
	var should_show := TouchHelper.is_touch_active() and _is_gameplay_active()
	if visible != should_show:
		visible = should_show
		if not should_show:
			_release_all_inputs()

	if TouchHelper.is_touch_active():
		var huds := get_tree().get_nodes_in_group("hud")
		for h in huds:
			var hints = h.get("hints_group")
			if is_instance_valid(hints) and hints.visible:
				hints.visible = false


func _process(delta: float) -> void:
	_refresh_visibility()
	if not visible:
		return

	var p := _get_player()

	# 1. Effortless Auto-Sprint on normal joystick push (or while holding Boost)
	var joy_pressed: bool = joystick and bool(joystick.get("is_pressed"))
	var joy_out: Vector2 = joystick.get("output") if joystick else Vector2.ZERO

	var want_sprint := (_boost_touch_idx != -1)
	if joy_pressed and joy_out.length() >= AUTO_SPRINT_THRESHOLD and joy_out.y < 0.35:
		want_sprint = true

	# If player holds BOOST without touching the left stick yet, propel forward automatically
	if _boost_touch_idx != -1 and not joy_pressed:
		Input.action_press("move_forward", 1.0)
		_boost_auto_fwd = true
	elif _boost_auto_fwd and (joy_pressed or _boost_touch_idx == -1):
		if not joy_pressed and Input.is_action_pressed("move_forward"):
			Input.action_release("move_forward")
		_boost_auto_fwd = false

	if want_sprint:
		if not _crouch_toggled and not _slide_latched:
			Input.action_press("sprint")
			_sprint_driven_by_touch = true
	elif _sprint_driven_by_touch:
		Input.action_release("sprint")
		_sprint_driven_by_touch = false

	# 2. Smart Slide Latch release when slide completes naturally
	if _slide_latch_grace > 0.0:
		_slide_latch_grace = maxf(0.0, _slide_latch_grace - delta)
	elif _slide_latched and is_instance_valid(p):
		var still_sliding: bool = p.has_method("is_sliding") and bool(p.call("is_sliding"))
		if not still_sliding and _slide_touch_idx == -1:
			_slide_latched = false
			if not _crouch_toggled:
				Input.action_release("crouch")
			_update_slide_visual()

	# 3. Sync Boost pad pure-white energy bar & readiness alpha
	if boost_fill_bar and is_instance_valid(p) and p.has_method("get_boost_energy"):
		var energy: float = float(p.call("get_boost_energy"))
		var max_e: float = float(p.call("get_boost_max_energy")) if p.has_method("get_boost_max_energy") else 100.0
		boost_fill_bar.max_value = max_e
		boost_fill_bar.value = energy
		var can_b: bool = bool(p.call("can_activate_boost")) if p.has_method("can_activate_boost") else true
		boost_pad.modulate.a = 1.0 if (can_b or _boost_touch_idx != -1) else 0.45

	# 4. Context-sensitive [ SEAL AIRLOCK ] button when inside Decontamination Chamber
	var show_seal := false
	var chamber := _get_decon_chamber()
	if is_instance_valid(chamber):
		var inside: bool = chamber.has_method("is_player_inside") and bool(chamber.call("is_player_inside"))
		var closed: bool = chamber.has_method("_is_door_closed") and bool(chamber.call("_is_door_closed"))
		var closing: bool = chamber.has_method("_is_door_closing") and bool(chamber.call("_is_door_closing"))
		show_seal = inside and not closed and not closing

	if interact_pad:
		interact_pad.visible = show_seal
		if show_seal:
			_interact_pulse += delta * 5.0
			interact_pad.modulate.a = 0.86 + sin(_interact_pulse) * 0.14


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		TouchHelper.notify_screen_touch()
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

		if not _is_gameplay_active():
			return

		if not visible:
			_refresh_visibility()

		var idx: int = event.index
		var pos: Vector2 = event.position

		if event.pressed:
			# 1. Pause button
			if _hit_control(pause_pad, pos, 10.0):
				_release_all_inputs()
				if is_instance_valid(_game_ui) and _game_ui.has_method("toggle_pause"):
					_game_ui.call("toggle_pause")
				get_viewport().set_input_as_handled()
				return

			# 2. Context-sensitive Seal Airlock button
			if interact_pad and interact_pad.visible and _hit_control(interact_pad, pos, 12.0):
				_trigger_airlock_seal()
				get_viewport().set_input_as_handled()
				return

			# 3. Jump Pad
			if _hit_control(jump_pad, pos, HIT_MARGIN) and _jump_touch_idx == -1:
				_jump_touch_idx = idx
				if _slide_latched or _crouch_toggled:
					_slide_latched = false
					_crouch_toggled = false
					Input.action_release("crouch")
					_update_slide_visual()
				Input.action_press("jump")
				_set_pad_highlight(jump_pad, true)
				get_viewport().set_input_as_handled()
				return

			# 4. Boost Pad
			if _hit_control(boost_pad, pos, HIT_MARGIN) and _boost_touch_idx == -1:
				_boost_touch_idx = idx
				if _crouch_toggled:
					_crouch_toggled = false
					Input.action_release("crouch")
					_update_slide_visual()
				Input.action_press("sprint")
				Input.action_press("boost")
				_sprint_driven_by_touch = true
				_set_pad_highlight(boost_pad, true)
				get_viewport().set_input_as_handled()
				return

			# 5. Slide / Crouch Pad
			if _hit_control(slide_pad, pos, HIT_MARGIN) and _slide_touch_idx == -1:
				_slide_touch_idx = idx
				_on_slide_pad_pressed()
				get_viewport().set_input_as_handled()
				return

			# 6. Fixed VirtualJoystick claims touches inside its grab circle via its own _input()
			if joystick and joystick.has_method("_can_claim_touch") and bool(joystick.call("_can_claim_touch", pos)):
				return

			# 7. Remaining screen area = Multi-Touch Camera Freelook
			if _look_touch_idx == -1:
				_look_touch_idx = idx
				get_viewport().set_input_as_handled()
				return
		else:
			var consumed := false
			if idx == _jump_touch_idx:
				_jump_touch_idx = -1
				Input.action_release("jump")
				_set_pad_highlight(jump_pad, false)
				consumed = true

			if idx == _boost_touch_idx:
				_boost_touch_idx = -1
				Input.action_release("boost")
				if _boost_auto_fwd:
					_boost_auto_fwd = false
					if Input.is_action_pressed("move_forward"):
						Input.action_release("move_forward")
				_set_pad_highlight(boost_pad, false)
				consumed = true

			if idx == _slide_touch_idx:
				_slide_touch_idx = -1
				_on_slide_pad_released()
				consumed = true

			if idx == _look_touch_idx:
				_look_touch_idx = -1
				consumed = true

			if consumed:
				get_viewport().set_input_as_handled()

	elif event is InputEventScreenDrag:
		if not visible or not _is_gameplay_active():
			return

		var drag_idx: int = event.index
		var is_look_finger := (
			drag_idx == _look_touch_idx
			or (_look_touch_idx == -1 and (
				drag_idx == _boost_touch_idx
				or drag_idx == _jump_touch_idx
				or drag_idx == _slide_touch_idx
			))
		)
		if is_look_finger:
			var p := _get_player()
			if is_instance_valid(p) and p.has_method("apply_touch_look"):
				p.call("apply_touch_look", event.relative)
			get_viewport().set_input_as_handled()


func _on_slide_pad_pressed() -> void:
	var p := _get_player()
	var h_speed: float = 0.0
	var min_slide_spd: float = 5.0
	if is_instance_valid(p):
		h_speed = Vector2(p.velocity.x, p.velocity.z).length()
		min_slide_spd = float(p.get("slide_min_speed"))

	if _slide_latched or _crouch_toggled:
		_slide_latched = false
		_crouch_toggled = false
		Input.action_release("crouch")
		_update_slide_visual()
		return

	if h_speed >= min_slide_spd:
		_slide_latched = true
		_slide_latch_grace = 0.16
		_crouch_toggled = false
		Input.action_press("crouch")
	else:
		_crouch_toggled = true
		_slide_latched = false
		_slide_latch_grace = 0.0
		Input.action_press("crouch")

	_update_slide_visual()


func _on_slide_pad_released() -> void:
	var p := _get_player()
	if _slide_latched and _slide_latch_grace <= 0.0 and is_instance_valid(p):
		var sliding_now: bool = p.has_method("is_sliding") and bool(p.call("is_sliding"))
		if not sliding_now:
			_slide_latched = false
			if not _crouch_toggled:
				Input.action_release("crouch")
	_update_slide_visual()


func _trigger_airlock_seal() -> void:
	Input.action_press("interact")
	call_deferred("_release_interact_deferred")
	var chamber := _get_decon_chamber()
	if is_instance_valid(chamber):
		var door = chamber.get("_door")
		if is_instance_valid(door) and door.has_method("close_door_now"):
			var closing: bool = chamber.has_method("_is_door_closing") and bool(chamber.call("_is_door_closing"))
			var closed: bool = chamber.has_method("_is_door_closed") and bool(chamber.call("_is_door_closed"))
			if not closing and not closed:
				door.call("close_door_now")
				if is_instance_valid(_game_ui) and _game_ui.has_method("show_interact_prompt"):
					_game_ui.call("show_interact_prompt", true, "AIRLOCK SEALING...")


func _release_interact_deferred() -> void:
	if Input.is_action_pressed("interact"):
		Input.action_release("interact")


func _hit_control(ctrl: Control, screen_pos: Vector2, margin: float) -> bool:
	if not is_instance_valid(ctrl) or not ctrl.is_visible_in_tree():
		return false
	return ctrl.get_global_rect().grow(margin).has_point(screen_pos)


func _set_pad_highlight(pad: PanelContainer, active: bool) -> void:
	if not is_instance_valid(pad):
		return
	var sb := pad.get_theme_stylebox("panel")
	if sb is StyleBoxFlat:
		var flat := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
		flat.bg_color = COL_PAD_ACTIVE if active else COL_PAD_IDLE
		flat.border_color = COL_BORDER_ACTIVE if active else COL_BORDER_IDLE
		pad.add_theme_stylebox_override("panel", flat)


func _update_slide_visual() -> void:
	if not is_instance_valid(slide_pad):
		return
	var active := _slide_latched or _crouch_toggled or (_slide_touch_idx != -1)
	if slide_label:
		slide_label.text = "CROUCH" if _crouch_toggled else "SLIDE"
	_set_pad_highlight(slide_pad, active)


func _release_all_inputs() -> void:
	_look_touch_idx = -1
	_jump_touch_idx = -1
	_slide_touch_idx = -1
	_boost_touch_idx = -1
	_slide_latched = false
	_crouch_toggled = false
	_sprint_driven_by_touch = false
	_boost_auto_fwd = false

	for act in ["jump", "boost", "crouch", "sprint", "interact", "move_left", "move_right", "move_forward", "move_back"]:
		if Input.is_action_pressed(act):
			Input.action_release(act)

	if joystick and joystick.has_method("_reset"):
		joystick.call("_reset")

	_set_pad_highlight(jump_pad, false)
	_set_pad_highlight(boost_pad, false)
	_update_slide_visual()
