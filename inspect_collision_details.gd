@tool
extends SceneTree

func _init():
	var file = FileAccess.open("res://inspect_collision_details.txt", FileAccess.WRITE)
	var world_scene = load("res://world/world.tscn")
	var root = world_scene.instantiate()
	
	# Add to tree so global_transform works properly
	var tree_root = root
	
	var nodes = []
	_find_nodes_by_name(root, "wall_4x4_224", nodes)
	
	for n in nodes:
		file.store_line("\n==========================================")
		file.store_line("Node name: " + n.name)
		var parent = n.get_parent()
		file.store_line("Parent name: " + parent.name)
		
		# Compute global transform manually by walking up to root
		var xform = _get_accum_transform(n)
		file.store_line("wall_4x4_224 accum transform: " + str(xform))
		file.store_line("  origin: " + str(xform.origin))
		file.store_line("  basis scale: " + str(xform.basis.get_scale()))
		file.store_line("  basis rotation: " + str(xform.basis.get_euler()))
		
		# Now check the StaticBody3D under wall_4x4_224
		for child in n.get_children():
			if child is StaticBody3D:
				var sb_xform = xform * child.transform
				file.store_line("  StaticBody3D accum transform: " + str(sb_xform))
				file.store_line("    origin: " + str(sb_xform.origin))
				for c in child.get_children():
					if c is CollisionShape3D:
						var col_xform = sb_xform * c.transform
						file.store_line("    CollisionShape3D accum transform: " + str(col_xform))
						file.store_line("      origin: " + str(col_xform.origin))
						file.store_line("      basis scale: " + str(col_xform.basis.get_scale()))
						if c.shape is BoxShape3D:
							file.store_line("      BoxShape3D local size: " + str(c.shape.size))
							var effective_size = c.shape.size * col_xform.basis.get_scale().abs()
							file.store_line("      BoxShape3D world effective size: " + str(effective_size))
							var aabb_min = col_xform.origin - effective_size * 0.5
							var aabb_max = col_xform.origin + effective_size * 0.5
							file.store_line("      World AABB min: " + str(aabb_min) + " max: " + str(aabb_max))
		
		# Now check parent's own collision and siblings
		file.store_line("--- Parent: " + parent.name + " collisions ---")
		var p_xform = _get_accum_transform(parent)
		file.store_line("Parent accum transform origin: " + str(p_xform.origin))
		for pchild in parent.get_children():
			if pchild is StaticBody3D:
				var p_sb_xform = p_xform * pchild.transform
				for c in pchild.get_children():
					if c is CollisionShape3D:
						var p_col_xform = p_sb_xform * c.transform
						file.store_line("  Parent StaticBody CollisionShape: " + c.name + " type: " + c.shape.get_class())
						file.store_line("    Origin: " + str(p_col_xform.origin))
						if c.shape is ConvexPolygonShape3D:
							var min_pt = Vector3(999999, 999999, 999999)
							var max_pt = Vector3(-999999, -999999, -999999)
							for pt in c.shape.points:
								var world_pt = p_col_xform * pt
								min_pt = min_pt.min(world_pt)
								max_pt = max_pt.max(world_pt)
							file.store_line("    World Bounds: min " + str(min_pt) + " max " + str(max_pt))
		
		# Also check sibling meshes and collisions under parent
		for sib in parent.get_children():
			if sib != n and sib is MeshInstance3D:
				var sib_xform = p_xform * sib.transform
				file.store_line("  Sibling Mesh: " + sib.name + " origin: " + str(sib_xform.origin))
				for sib_child in sib.get_children():
					if sib_child is StaticBody3D:
						var sib_sb_xform = sib_xform * sib_child.transform
						for sc in sib_child.get_children():
							if sc is CollisionShape3D:
								var sc_xform = sib_sb_xform * sc.transform
								file.store_line("    Sibling Col: " + sc.name + " type: " + sc.shape.get_class())
								if sc.shape is ConvexPolygonShape3D:
									var min_pt = Vector3(999999, 999999, 999999)
									var max_pt = Vector3(-999999, -999999, -999999)
									for pt in sc.shape.points:
										var world_pt = sc_xform * pt
										min_pt = min_pt.min(world_pt)
										max_pt = max_pt.max(world_pt)
									file.store_line("      World Bounds: min " + str(min_pt) + " max " + str(max_pt))
	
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

func _find_nodes_by_name(node: Node, target_name: String, result: Array):
	if target_name in node.name:
		result.append(node)
	for child in node.get_children():
		_find_nodes_by_name(child, target_name, result)
