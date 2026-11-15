extends Marker3D

# ==============================================================================
# PLAYER START
# Marks the player's spawn location and facing direction.
# On scene load, it teleports any node in the "player" group to its position
# and aligns the player to face the +X axis (the red arrow in the Godot 3D editor).
# ==============================================================================

func _ready() -> void:
	call_deferred("_teleport_player")


func _teleport_player() -> void:
	for body in get_tree().get_nodes_in_group("player"):
		# Position
		body.global_position = global_position
		
		# In Godot, the player's forward direction is -Z.
		# The red arrow in the 3D editor represents local +X (global_transform.basis.x).
		var target_forward: Vector3 = global_transform.basis.x.normalized()
		
		# Calculate yaw angle on the horizontal (X-Z) plane so player's -Z points along target_forward
		var yaw: float = atan2(-target_forward.x, -target_forward.z)
		body.global_rotation = Vector3(0.0, yaw, 0.0)
		
		# Vertical pitch (looking up/down if +X vector is tilted vertically)
		var head_node: Node3D = body.get_node_or_null("%Head")
		if head_node:
			var pitch: float = asin(clamp(target_forward.y, -1.0, 1.0))
			head_node.rotation.x = clamp(pitch, deg_to_rad(-80), deg_to_rad(80))
			head_node.rotation.y = 0.0
			head_node.rotation.z = 0.0
			
		break
