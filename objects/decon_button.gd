extends Node3D

const TouchHelper = preload("res://core/touch_helper.gd")

# ==============================================================================
# DECONTAMINATION CHAMBER TRIGGER
#
# Win condition: door is fully closed AND player is physically inside the chamber.
# Player can enter and roam freely while the door is still open — no win screen.
#
# Detection: purely a coordinate box check every physics frame.
# Chamber AABB (world space):  X 125.5–138  Z -11–-0.5  Y -5.5–3.5
# Door (slide_door2) sits at X=124.5, so the player must pass the threshold.
# ==============================================================================

const CHAMBER_MIN := Vector3(125.5, -5.5, -11.0)
const CHAMBER_MAX := Vector3(138.0,  3.5,  -0.5)

var _activated: bool = false
var _player_inside: bool = false
var _was_door_closing: bool = false
var _game_ui = null
var _door = null          # TimedChamberDoor (slide_door2)
var _pulse_time: float = 0.0

@onready var _cap_mesh: MeshInstance3D = get_node_or_null("ButtonCapMesh")
@onready var _light: OmniLight3D       = get_node_or_null("ButtonCapMesh/OmniLight3D")


func _ready() -> void:
	add_to_group("decon_chamber")
	# Disable pedestal collision so it doesn't block the player inside
	var pedestal := get_node_or_null("PedestalStatic") as CollisionObject3D
	if pedestal:
		for c in pedestal.get_children():
			if c is CollisionShape3D:
				c.disabled = true
	# Defer door/game_ui lookup so both nodes have finished their own _ready()
	call_deferred("_deferred_connect")


func _deferred_connect() -> void:
	_find_game_ui()
	_find_door()


# ── public API ────────────────────────────────────────────────────────────────

func is_player_inside() -> bool:
	return _player_inside or _player_in_chamber()


func force_decontaminate() -> void:
	# Called by game_ui when the timer hits 0 and player is inside
	if not _activated:
		if is_instance_valid(_door) and _door.has_method("close_door_now"):
			_door.close_door_now()
		_activate()


func reset_chamber() -> void:
	_activated = false
	_player_inside = false
	if _cap_mesh:
		_cap_mesh.position.y = 1.05
	if _light:
		_light.light_energy = 2.0


# ── internal helpers ──────────────────────────────────────────────────────────

func _find_game_ui() -> void:
	var guis := get_tree().get_nodes_in_group("game_ui")
	if guis.size() > 0:
		_game_ui = guis[0]
	else:
		_game_ui = get_tree().root.find_child("GameUI", true, false)


func _find_door() -> void:
	var doors := get_tree().get_nodes_in_group("chamber_door")
	if doors.size() > 0:
		_door = doors[0]
	else:
		var d2 := get_tree().root.find_child("slide_door2", true, false)
		if d2:
			_door = d2.find_child("slide_door", true, false)
			if not _door:
				_door = d2
		else:
			_door = get_tree().root.find_child("slide_door", true, false)
	if is_instance_valid(_door) and _door.has_signal("door_fully_closed"):
		if not _door.door_fully_closed.is_connected(_on_door_fully_closed):
			_door.door_fully_closed.connect(_on_door_fully_closed)


func _is_door_closed() -> bool:
	if is_instance_valid(_door):
		if _door.has_method("is_door_closed"):
			return _door.is_door_closed()
		return bool(_door.get("_is_closed"))
	return false


func _is_door_closing() -> bool:
	if is_instance_valid(_door):
		if _door.has_method("is_door_closing"):
			return _door.is_door_closing()
		return bool(_door.get("_force_closing"))
	return false


func _player_in_chamber() -> bool:
	var p := _get_player()
	if not (p and is_instance_valid(p)):
		return false
	var pos: Vector3 = p.global_position
	return (pos.x >= CHAMBER_MIN.x and pos.x <= CHAMBER_MAX.x and
			pos.y >= CHAMBER_MIN.y and pos.y <= CHAMBER_MAX.y and
			pos.z >= CHAMBER_MIN.z and pos.z <= CHAMBER_MAX.z)


func _get_player() -> Node3D:
	var players := get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		return players[0] as Node3D
	return null


# ── main loop ─────────────────────────────────────────────────────────────────

func _physics_process(delta: float) -> void:
	if _activated:
		return

	# Retry door connection if not found yet
	if not is_instance_valid(_door):
		_find_door()

	# Light pulse
	if _light:
		_pulse_time += delta * 4.0
		_light.light_energy = 2.0 + sin(_pulse_time) * 0.8

	# Check player inside and door closing transition
	var inside := _player_in_chamber()
	var door_closing := _is_door_closing()
	if inside != _player_inside or door_closing != _was_door_closing:
		_player_inside = inside
		_was_door_closing = door_closing
		_update_prompt()

	# Win only when BOTH conditions are true
	if _player_inside and _is_door_closed():
		_activate()


# Called by DoorController signal when door finishes closing
func _on_door_fully_closed() -> void:
	if not _activated and (_player_inside or _player_in_chamber()):
		_player_inside = true
		_activate()


func _update_prompt() -> void:
	if _game_ui == null:
		_find_game_ui()
	if _game_ui and _game_ui.has_method("show_interact_prompt"):
		if _player_inside and not _is_door_closed():
			if _is_door_closing():
				_game_ui.show_interact_prompt(true, "AIRLOCK SEALING...")
			elif TouchHelper.is_touch_active():
				_game_ui.show_interact_prompt(true, "TAP [ SEAL AIRLOCK ]  ( OR WAIT FOR DOOR TO CLOSE )")
			else:
				_game_ui.show_interact_prompt(true, "[ E / CLICK ]  SEAL AIRLOCK  ( OR WAIT FOR DOOR TO CLOSE )")
		else:
			_game_ui.show_interact_prompt(false)


func _activate() -> void:
	if _activated:
		return
	_activated = true

	if _cap_mesh:
		var tw := create_tween()
		tw.tween_property(_cap_mesh, "position:y", 0.98, 0.08)
	if _light:
		_light.light_energy = 4.0

	if _game_ui == null:
		_find_game_ui()
	if _game_ui:
		if _game_ui.has_method("show_interact_prompt"):
			_game_ui.show_interact_prompt(false)
		if _game_ui.has_method("trigger_win"):
			_game_ui.trigger_win()
			return

	# Fallback
	for g in get_tree().get_nodes_in_group("game_ui"):
		if g.has_method("trigger_win"):
			g.trigger_win()
			return


# [E] or [F] or Click to manually seal the airlock while inside
func _unhandled_input(event: InputEvent) -> void:
	if _activated:
		return
	var is_interact_action := event.is_action_pressed("interact", false)
	var is_key := false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_E or event.physical_keycode == KEY_F:
			is_key = true
	var is_mouse_click := false
	if not TouchHelper.is_touch_active() and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		is_mouse_click = true

	if is_interact_action or is_key or is_mouse_click:
		if (_player_inside or _player_in_chamber()) and not _is_door_closed():
			# Ignore input if the door is already in the process of closing
			if _is_door_closing():
				return
			if is_instance_valid(_door) and _door.has_method("close_door_now"):
				_door.close_door_now()
				_was_door_closing = true
				if _game_ui and _game_ui.has_method("show_interact_prompt"):
					_game_ui.show_interact_prompt(true, "AIRLOCK SEALING...")
