extends Marker3D

# ==============================================================================
# PLAYER START
# Marks the player's spawn location and facing direction.
# On scene load, it teleports any node in the "player" group to its position,
# snaps the player's feet safely onto the floor surface, and aligns the player
# to face the +X axis (the red arrow in the Godot 3D editor).
# ==============================================================================

func _ready() -> void:
	call_deferred("_teleport_player")


func _teleport_player() -> void:
	for body in get_tree().get_nodes_in_group("player"):
		var target_pos: Vector3 = global_position
		
		# Raycast down to find the exact floor surface so the player never drops from mid-air onto thin colliders
		var world_3d := get_world_3d()
		if world_3d:
			var space := world_3d.direct_space_state
			if space:
				var ray := PhysicsRayQueryParameters3D.create(
					global_position + Vector3(0.0, 1.5, 0.0),
					global_position + Vector3(0.0, -10.0, 0.0)
				)
				ray.exclude = [body]
				var hit := space.intersect_ray(ray)
				if hit:
					target_pos.y = hit.position.y + 0.02
		
		body.global_position = target_pos
		body.velocity = Vector3.ZERO
		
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
