extends Node3D

# ==============================================================================
# DECONTAMINATION CHAMBER TRIGGER
# Automatically triggers the "DECONTAMINATED" win screen as soon as the
# player enters / touches the chamber collision volume (decon_collision).
# Detects the player from any entrance angle, facing front or backwards,
# walking, sprinting, boosting, sliding, or crouching.
# ==============================================================================

var _activated: bool = false
var _game_ui = null
var _pulse_time: float = 0.0

@onready var _area: Area3D = $TriggerArea if has_node("TriggerArea") else find_child("TriggerArea", true, false)
@onready var _cap_mesh: MeshInstance3D = get_node_or_null("ButtonCapMesh")
@onready var _light: OmniLight3D = get_node_or_null("ButtonCapMesh/OmniLight3D")


func _ready() -> void:
	add_to_group("decon_chamber")
	_find_game_ui()
	_setup_collision()


func _setup_collision() -> void:
	# Disable pedestal collision if present so it doesn't obstruct player movement inside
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
		# Listen to all collision layers to guarantee player detection
		_area.collision_mask = 0xFFFFFFFF

		if not _area.body_entered.is_connected(_on_body_entered):
			_area.body_entered.connect(_on_body_entered)
		if not _area.body_shape_entered.is_connected(_on_body_shape_entered):
			_area.body_shape_entered.connect(_on_body_shape_entered)
		if not _area.area_entered.is_connected(_on_area_entered):
			_area.area_entered.connect(_on_area_entered)


func _find_game_ui() -> void:
	var guis := get_tree().get_nodes_in_group("game_ui")
	if guis.size() > 0:
		_game_ui = guis[0]
	elif get_tree().root:
		_game_ui = get_tree().root.find_child("GameUI", true, false)


func _physics_process(delta: float) -> void:
	if _activated:
		return

	# Light pulse animation if light exists
	if _light and _light.visible:
		_pulse_time += delta * 4.0
		_light.light_energy = 2.0 + sin(_pulse_time) * 0.8

	# Continuous overlap check to catch any fast-moving slides or edge-case steps
	if is_instance_valid(_area):
		for body in _area.get_overlapping_bodies():
			if _try_trigger_win(body):
				return

		for area in _area.get_overlapping_areas():
			if _try_trigger_win(area):
				return


func _on_body_entered(body: Node3D) -> void:
	_try_trigger_win(body)


func _on_body_shape_entered(_body_rid: RID, body: Node3D, _body_shape_index: int, _local_shape_index: int) -> void:
	_try_trigger_win(body)


func _on_area_entered(area: Area3D) -> void:
	_try_trigger_win(area)


func _is_player(node: Node) -> bool:
	if node == null:
		return false
	if node.is_in_group("player"):
		return true
	if node is CharacterBody3D:
		return true
	var node_name := node.name.to_lower()
	if node_name == "player" or "player" in node_name:
		return true
	var parent := node.get_parent()
	if parent:
		if parent.is_in_group("player") or parent is CharacterBody3D or "player" in parent.name.to_lower():
			return true
	return false


func _try_trigger_win(candidate: Node) -> bool:
	if _activated:
		return false
	if not _is_player(candidate):
		return false

	_activate()
	return true


func _activate() -> void:
	if _activated:
		return

	if _game_ui == null:
		_find_game_ui()

	if _game_ui and bool(_game_ui.get("game_ended")):
		return

	_activated = true
	print("[DeconChamber] Player reached decontamination chamber! Triggering DECONTAMINATED win screen.")

	# Visual press feedback if cap mesh exists
	if _cap_mesh and _cap_mesh.visible:
		var tw := create_tween()
		tw.tween_property(_cap_mesh, "position:y", 0.98, 0.08)
	if _light:
		_light.light_energy = 4.0

	# Hide prompt and trigger win screen
	if _game_ui:
		if _game_ui.has_method("show_interact_prompt"):
			_game_ui.show_interact_prompt(false)
		if _game_ui.has_method("trigger_win"):
			_game_ui.trigger_win()
			return

	# Fallback: search tree for any game_ui
	var guis := get_tree().get_nodes_in_group("game_ui")
	for g in guis:
		if g.has_method("trigger_win"):
			g.trigger_win()
			return


# Fallback manual interact support
func _unhandled_input(event: InputEvent) -> void:
	if _activated:
		return
	if event.is_action_pressed("interact", false):
		# If player is anywhere in chamber or near
		if is_instance_valid(_area):
			for b in _area.get_overlapping_bodies():
				if _is_player(b):
					_activate()
					return


func reset_chamber() -> void:
	_activated = false
	if _cap_mesh and _cap_mesh.visible:
		_cap_mesh.position.y = 1.05
	if _light:
		_light.light_energy = 2.0
