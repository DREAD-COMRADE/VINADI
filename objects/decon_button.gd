extends Node3D

# ==============================================================================
# DECONTAMINATION CHAMBER TRIGGER
# Tracks when player enters the chamber.
# DOES NOT trigger win immediately upon entering.
# Player can freely roam inside the chamber while the door closes.
# ONLY triggers DECONTAMINATED after:
#   1. The decontamination door is fully closed, AND
#   2. The player is inside the chamber.
# ==============================================================================

var _activated: bool = false
var _player_inside: bool = false
var _game_ui = null
var _door = null
var _pulse_time: float = 0.0

@onready var _area: Area3D = $TriggerArea if has_node("TriggerArea") else find_child("TriggerArea", true, false)
@onready var _cap_mesh: MeshInstance3D = get_node_or_null("ButtonCapMesh")
@onready var _light: OmniLight3D = get_node_or_null("ButtonCapMesh/OmniLight3D")


func _ready() -> void:
	add_to_group("decon_chamber")
	_find_game_ui()
	_find_door()
	_setup_collision()


func is_player_inside() -> bool:
	return _player_inside


func _find_game_ui() -> void:
	var guis := get_tree().get_nodes_in_group("game_ui")
	if guis.size() > 0:
		_game_ui = guis[0]
	elif get_tree().root:
		_game_ui = get_tree().root.find_child("GameUI", true, false)


func _find_door() -> void:
	var doors := get_tree().get_nodes_in_group("chamber_door")
	if doors.size() > 0:
		_door = doors[0]
		if _door.has_signal("door_fully_closed"):
			if not _door.door_fully_closed.is_connected(_on_door_fully_closed):
				_door.door_fully_closed.connect(_on_door_fully_closed)
	elif get_tree().root:
		_door = get_tree().root.find_child("slide_door", true, false)
		if _door and _door.has_signal("door_fully_closed"):
			if not _door.door_fully_closed.is_connected(_on_door_fully_closed):
				_door.door_fully_closed.connect(_on_door_fully_closed)


func _setup_collision() -> void:
	var pedestal_static := get_node_or_null("PedestalStatic") as CollisionObject3D
	if pedestal_static:
		for child in pedestal_static.get_children():
			if child is CollisionShape3D:
				child.disabled = true

	if not is_instance_valid(_area):
		_area = find_child("TriggerArea", true, false) as Area3D

	if _area:
		_area.monitoring = true
		_area.monitorable = true
		_area.collision_mask = 0xFFFFFFFF

		# Expand collision shape to cover entire interior of the decontamination chamber
		var col: CollisionShape3D = _area.find_child("decon_collision", true, false) as CollisionShape3D
		if not col and _area.get_child_count() > 0:
			col = _area.get_child(0) as CollisionShape3D
		if col:
			var box := BoxShape3D.new()
			box.size = Vector3(10.0, 5.0, 8.0)
			col.shape = box
			col.global_position = Vector3(130.0, -2.5, -5.5)

		if not _area.body_entered.is_connected(_on_body_entered):
			_area.body_entered.connect(_on_body_entered)
		if not _area.body_exited.is_connected(_on_body_exited):
			_area.body_exited.connect(_on_body_exited)


func _physics_process(delta: float) -> void:
	if _activated:
		return

	if not is_instance_valid(_door):
		_find_door()

	# Light pulse
	if _light and _light.visible:
		_pulse_time += delta * 4.0
		_light.light_energy = 2.0 + sin(_pulse_time) * 0.8

	# Check player presence inside chamber
	var inside := false
	if is_instance_valid(_area):
		for b in _area.get_overlapping_bodies():
			if _is_player(b):
				inside = true
				break
	if not inside:
		var p := _get_player()
		if p and is_instance_valid(p):
			inside = _is_coords_inside_chamber(p.global_position)

	if inside != _player_inside:
		_player_inside = inside
		_update_prompt()

	# If player is inside AND door is closed -> trigger decontaminated!
	if _player_inside and _is_door_closed():
		_activate()


func _update_prompt() -> void:
	if _game_ui == null:
		_find_game_ui()
	if _game_ui and _game_ui.has_method("show_interact_prompt"):
		if _player_inside and not _is_door_closed():
			_game_ui.show_interact_prompt(true, "[ E ] SEAL AIRLOCK (OR WAIT FOR DOOR TO CLOSE)")
		else:
			_game_ui.show_interact_prompt(false)


func _on_body_entered(body: Node3D) -> void:
	if _is_player(body):
		_player_inside = true
		_update_prompt()
		if _is_door_closed():
			_activate()


func _on_body_exited(body: Node3D) -> void:
	if _is_player(body):
		var p := _get_player()
		if p and is_instance_valid(p):
			if not _is_coords_inside_chamber(p.global_position):
				_player_inside = false
				_update_prompt()


func _on_door_fully_closed() -> void:
	if _player_inside and not _activated:
		_activate()


func _is_door_closed() -> bool:
	if is_instance_valid(_door):
		if _door.has_method("is_door_closed"):
			return _door.is_door_closed()
		return bool(_door.get("_is_closed"))
	return false


func _is_coords_inside_chamber(pos: Vector3) -> bool:
	# Chamber interior is X: 124.8 to 136.5, Z: -10.0 to -1.0, Y: -5.0 to 1.5
	return pos.x >= 124.8 and pos.x <= 136.5 and pos.z >= -10.0 and pos.z <= -1.0 and pos.y >= -5.0 and pos.y <= 1.5


func _is_player(node: Node) -> bool:
	if node == null:
		return false
	if node.is_in_group("player") or node is CharacterBody3D:
		return true
	var node_name := node.name.to_lower()
	if node_name == "player" or "player" in node_name:
		return true
	var parent := node.get_parent()
	if parent:
		if parent.is_in_group("player") or parent is CharacterBody3D or "player" in parent.name.to_lower():
			return true
	return false


func _get_player() -> Node3D:
	var players := get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		return players[0] as Node3D
	return null


func _activate() -> void:
	if _activated:
		return
	_activated = true
	print("[DeconChamber] Door is fully closed and player is inside! Triggering DECONTAMINATED win screen.")

	if _cap_mesh and _cap_mesh.visible:
		var tw := create_tween()
		tw.tween_property(_cap_mesh, "position:y", 0.98, 0.08)
	if _light:
		_light.light_energy = 4.0

	if _game_ui:
		if _game_ui.has_method("show_interact_prompt"):
			_game_ui.show_interact_prompt(false)
		if _game_ui.has_method("trigger_win"):
			_game_ui.trigger_win()
			return

	var guis := get_tree().get_nodes_in_group("game_ui")
	for g in guis:
		if g.has_method("trigger_win"):
			g.trigger_win()
			return


func force_decontaminate() -> void:
	if not _activated:
		if is_instance_valid(_door) and _door.has_method("close_door_now"):
			_door.close_door_now()
		_activate()


func _unhandled_input(event: InputEvent) -> void:
	if _activated:
		return
	if event.is_action_pressed("interact", false):
		if _player_inside and not _is_door_closed():
			if is_instance_valid(_door) and _door.has_method("close_door_now"):
				_door.close_door_now()
				if _game_ui and _game_ui.has_method("show_interact_prompt"):
					_game_ui.show_interact_prompt(true, "SEALING AIRLOCK DOOR...")


func reset_chamber() -> void:
	_activated = false
	_player_inside = false
	if _cap_mesh and _cap_mesh.visible:
		_cap_mesh.position.y = 1.05
	if _light:
		_light.light_energy = 2.0
