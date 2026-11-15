@tool
extends SceneTree

func _init():
	var file = FileAccess.open("res://mesh_analysis.txt", FileAccess.WRITE)
	var world_scene = load("res://world/world.tscn")
	var root = world_scene.instantiate()
	
	# Let's inspect stair_006, stair_007, stair_008, stair_009 and their wall_4x4_224 children
	for stair_name in ["stair_006", "stair_007", "stair_008", "stair_009"]:
		var stair_node = root.find_child(stair_name, true, false)
		if not stair_node:
			continue
		file.store_line("\n==========================================")
		file.store_line("ANALYZING " + stair_name)
		var s_xform = _get_accum_transform(stair_node)
		file.store_line("Stair transform: " + str(s_xform))
		
		# Find wall_4x4_224 under stair
		var wall = stair_node.find_child("wall_4x4_224", false, false)
		if wall:
			var w_xform = s_xform * wall.transform
			file.store_line("  wall_4x4_224 world transform: " + str(w_xform))
			var m = wall.mesh as ArrayMesh
			if m:
				var arrays = m.surface_get_arrays(0)
				var verts = arrays[Mesh.ARRAY_VERTEX]
				file.store_line("  wall_4x4_224 mesh vertices in WORLD space:")
				for v in verts:
					file.store_line("    " + str(w_xform * v))
					
			# Now let's inspect wall_4x4_224's collision shape
			var sb = wall.find_child("StaticBody3D", false, false)
			if sb:
				var col = sb.find_child("CollisionShape3D", false, false)
				if col and col.shape:
					var col_xform = w_xform * sb.transform * col.transform
					file.store_line("  wall_4x4_224 Collision world origin: " + str(col_xform.origin))
					file.store_line("  wall_4x4_224 Collision shape: " + col.shape.get_class())
					if col.shape is BoxShape3D:
						file.store_line("    local size: " + str(col.shape.size))
						file.store_line("    scale: " + str(col_xform.basis.get_scale()))
		
		# Now let's inspect the stair's OWN collision shape
		var s_sb = stair_node.find_child("StaticBody3D", false, false)
		if s_sb:
			var s_col = s_sb.find_child("CollisionShape3D", false, false)
			if s_col and s_col.shape:
				var s_col_xform = s_xform * s_sb.transform * s_col.transform
				file.store_line("  Stair Collision shape: " + s_col.shape.get_class())
				if s_col.shape is ConvexPolygonShape3D:
					file.store_line("  Stair Convex points in WORLD space:")
					for pt in s_col.shape.points:
						file.store_line("    " + str(s_col_xform * pt))
						
		# Also check wall_4x4_243 under stair
		var wall243 = stair_node.find_child("wall_4x4_243", false, false)
		if wall243:
			var w243_xform = s_xform * wall243.transform
			file.store_line("  wall_4x4_243 world origin: " + str(w243_xform.origin))
			var sb243 = wall243.find_child("StaticBody3D", false, false)
			if sb243:
				var col243 = sb243.find_child("CollisionShape3D", false, false)
				if col243 and col243.shape:
					var c243_xform = w243_xform * sb243.transform * col243.transform
					file.store_line("  wall_4x4_243 collision shape: " + col243.shape.get_class())
					if col243.shape is ConvexPolygonShape3D:
						file.store_line("  wall_4x4_243 Convex points in WORLD space:")
						for pt in col243.shape.points:
							file.store_line("    " + str(c243_xform * pt))

	file.close()
	root.free()
	quit()

func _get_accum_transform(node: Node3D) -> Transform3D:
	var curr: Node = node
	var xform = Transform3D.IDENTITY
	var chain = []
	while curr and curr is Node3D:
		chain.push_front(curr)
		curr = curr.get_parent()
	for n in chain:
		xform = xform * (n as Node3D).transform
	return xform
