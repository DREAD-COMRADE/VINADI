extends SceneTree

func _initialize():
	var world_scene = load("res://world/world.tscn")
	var world = world_scene.instantiate()
	root.add_child(world)
	
	# Wait for physics state sync
	await process_frame
	await physics_frame
	
	var file = FileAccess.open("res://real_physics_test.txt", FileAccess.WRITE)
	file.store_line("=== REAL GODOT PHYSICS TEST ===")
	
	var space_state = world.get_world_3d().direct_space_state
	
	# Test standing capsule and crouching capsule
	var stand_shape = CapsuleShape3D.new()
	stand_shape.radius = 0.4
	stand_shape.height = 1.8
	
	var crouch_shape = CapsuleShape3D.new()
	crouch_shape.radius = 0.4
	crouch_shape.height = 1.0
	
	# Let's find all 4 wall_4x4_224 nodes
	var walls = []
	_find_nodes_by_name(world, "wall_4x4_224", walls)
	file.store_line("Found wall_4x4_224 instances: " + str(walls.size()))
	
	for w in walls:
		file.store_line("\n=======================================================")
		file.store_line("TESTING WALL: " + str(w.get_path()))
		var parent = w.get_parent()
		file.store_line("Parent: " + parent.name)
		
		# Get world transform of this wall
		var w_xform = w.global_transform
		file.store_line("Global origin: " + str(w_xform.origin))
		
		# Sample a grid of points on this mesh
		for lx in [-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 1.5]:
			for lz in [-1.5, -1.0, -0.5, 0.0, 0.5, 1.0, 1.5]:
				var local_pt = Vector3(lx, 0.0, lz)
				var world_surface_pt = w_xform * local_pt
				
				# Test standing
				var stand_query = PhysicsShapeQueryParameters3D.new()
				stand_query.shape = stand_shape
				stand_query.transform = Transform3D(Basis.IDENTITY, world_surface_pt + Vector3(0, 0.9, 0))
				var wall_sb = w.find_child("StaticBody3D", false, false)
				if wall_sb:
					stand_query.exclude = [wall_sb]
					
				var stand_results = space_state.intersect_shape(stand_query, 32)
				
				# Test crouching
				var crouch_query = PhysicsShapeQueryParameters3D.new()
				crouch_query.shape = crouch_shape
				crouch_query.transform = Transform3D(Basis.IDENTITY, world_surface_pt + Vector3(0, 0.5, 0))
				if wall_sb:
					crouch_query.exclude = [wall_sb]
					
				var crouch_results = space_state.intersect_shape(crouch_query, 32)
				
				var stand_names = []
				for r in stand_results:
					var col_obj = r["collider"]
					stand_names.append(col_obj.get_parent().name if col_obj.get_parent() else col_obj.name)
					
				var crouch_names = []
				for r in crouch_results:
					var col_obj = r["collider"]
					crouch_names.append(col_obj.get_parent().name if col_obj.get_parent() else col_obj.name)
					
				if stand_results.size() > 0 and crouch_results.size() == 0:
					file.store_line(">>> BLOCKED STANDING, FREE CROUCHING at world " + str(world_surface_pt) + " (local " + str(local_pt) + "):")
					file.store_line("    Blocked by: " + str(stand_names))
					for r in stand_results:
						var col_node = r["collider"]
						file.store_line("      Full path: " + str(col_node.get_path()))
						for ch in col_node.get_children():
							if ch is CollisionShape3D and ch.shape:
								file.store_line("      Shape: " + ch.shape.get_class())
								if ch.shape is BoxShape3D:
									file.store_line("        Box size: " + str(ch.shape.size))
								elif ch.shape is ConvexPolygonShape3D:
									file.store_line("        Convex pts: " + str(ch.shape.points.size()))
				elif stand_results.size() > 0 and crouch_results.size() > 0:
					file.store_line("Blocked BOTH at world " + str(world_surface_pt) + " by stand: " + str(stand_names) + " crouch: " + str(crouch_names))

	file.close()
	quit()

func _find_nodes_by_name(node: Node, target_name: String, result: Array):
	if target_name in node.name:
		result.append(node)
	for child in node.get_children():
		_find_nodes_by_name(child, target_name, result)
