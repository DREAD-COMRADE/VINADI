@tool
extends SceneTree

func _init():
	var file = FileAccess.open("res://obstacle_report.txt", FileAccess.WRITE)
	file.store_line("=== DETECT OBSTACLES REPORT ===")
	
	var world_scene = load("res://world/world.tscn")
	var root = world_scene.instantiate()
	root_node_add_to_tree_manually(root)
	
	# We want physics to work, so let's inspect with DirectSpaceState3D
	# In SceneTree script, we can add root to root viewport or SceneTree.
	# But even without physics simulation, we can query shapes against all StaticBody3D in the tree!
	
	# Let's collect ALL StaticBody3D / CollisionShape3D in the entire scene with their global transforms and shapes!
	var all_colliders = []
	_collect_all_colliders(root, Transform3D.IDENTITY, all_colliders)
	file.store_line("Total colliders found in world: " + str(all_colliders.size()))
	
	# Find all wall_4x4_224 instances
	var target_nodes = []
	_find_nodes_by_name(root, "wall_4x4_224", target_nodes)
	
	var stand_capsule = CapsuleShape3D.new()
	stand_capsule.radius = 0.4
	stand_capsule.height = 1.8
	
	var crouch_capsule = CapsuleShape3D.new()
	crouch_capsule.radius = 0.4
	crouch_capsule.height = 1.0
	
	for tn in target_nodes:
		var t_xform = _get_accum_transform(tn)
		var p_name = tn.get_parent().name
		file.store_line("\n==================================================")
		file.store_line("Analyzing: " + tn.name + " under " + p_name)
		file.store_line("wall_4x4_224 World Origin: " + str(t_xform.origin))
		
		# Find the walk surface of wall_4x4_224
		# It's a plane/box. Let's sample a grid of points on this mesh surface!
		# If effective size is 4x4, let's sample x from -1.8 to +1.8, z from -1.8 to +1.8
		# Let's inspect mesh vertices to know exact surface
		var mesh_aabb = tn.mesh.get_aabb()
		file.store_line("Mesh AABB local: " + str(mesh_aabb))
		var world_aabb_min = t_xform * mesh_aabb.position
		var world_aabb_max = t_xform * (mesh_aabb.position + mesh_aabb.size)
		file.store_line("Mesh approx world min: " + str(world_aabb_min) + " max: " + str(world_aabb_max))
		
		# Find all colliders whose bounding box overlaps with wall_4x4_224 world area (expanded by 3m height)
		var area_min = Vector3(
			min(world_aabb_min.x, world_aabb_max.x) - 0.5,
			min(world_aabb_min.y, world_aabb_max.y) - 0.2,
			min(world_aabb_min.z, world_aabb_max.z) - 0.5
		)
		var area_max = Vector3(
			max(world_aabb_min.x, world_aabb_max.x) + 0.5,
			max(world_aabb_min.y, world_aabb_max.y) + 3.0, # headroom!
			max(world_aabb_min.z, world_aabb_max.z) + 0.5
		)
		file.store_line("Search volume: " + str(area_min) + " to " + str(area_max))
		
		file.store_line("Colliders overlapping this volume:")
		for col in all_colliders:
			# col has: node (CollisionShape3D), shape, xform, bounds_min, bounds_max
			# check AABB overlap
			if _aabb_overlaps(area_min, area_max, col.bounds_min, col.bounds_max):
				file.store_line("  -> Collider: " + col.path)
				file.store_line("     Shape: " + col.shape.get_class() + " Bounds: " + str(col.bounds_min) + " to " + str(col.bounds_max))
				if col.shape is BoxShape3D:
					file.store_line("     Box size: " + str(col.shape.size))
				elif col.shape is ConvexPolygonShape3D:
					file.store_line("     Convex points (" + str(col.shape.points.size()) + "): " + str(col.shape.points))
				elif col.shape is ConcavePolygonShape3D:
					var faces = col.shape.get_faces()
					file.store_line("     Concave faces count: " + str(faces.size()))
					for f_idx in range(min(12, faces.size())):
						var wf = col.xform * faces[f_idx]
						file.store_line("       face pt " + str(f_idx) + ": " + str(wf))
	
	file.close()
	root.free()
	quit()

func root_node_add_to_tree_manually(root):
	pass

func _aabb_overlaps(min1: Vector3, max1: Vector3, min2: Vector3, max2: Vector3) -> bool:
	return (min1.x <= max2.x and max1.x >= min2.x) and \
		   (min1.y <= max2.y and max1.y >= min2.y) and \
		   (min1.z <= max2.z and max1.z >= min2.z)

func _collect_all_colliders(node: Node, parent_xform: Transform3D, list: Array):
	var curr_xform = parent_xform
	if node is Node3D:
		curr_xform = parent_xform * node.transform
		
	if node is CollisionShape3D and node.shape:
		var bounds = _calc_shape_bounds(node.shape, curr_xform)
		list.append({
			"path": node.get_path() if node.is_inside_tree() else _get_dummy_path(node),
			"shape": node.shape,
			"xform": curr_xform,
			"bounds_min": bounds.min,
			"bounds_max": bounds.max
		})
		
	for child in node.get_children():
		_collect_all_colliders(child, curr_xform, list)

func _get_dummy_path(node: Node) -> String:
	var p = node.name
	var curr = node.get_parent()
	while curr:
		p = curr.name + "/" + p
		curr = curr.get_parent()
	return p

func _calc_shape_bounds(shape: Shape3D, xform: Transform3D) -> Dictionary:
	var min_pt = Vector3(999999, 999999, 999999)
	var max_pt = Vector3(-999999, -999999, -999999)
	
	if shape is BoxShape3D:
		var h = shape.size * 0.5
		var corners = [
			Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z),
			Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z),
			Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z),
			Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z),
		]
		for c in corners:
			var wc = xform * c
			min_pt = min_pt.min(wc)
			max_pt = max_pt.max(wc)
	elif shape is ConvexPolygonShape3D:
		for pt in shape.points:
			var wpt = xform * pt
			min_pt = min_pt.min(wpt)
			max_pt = max_pt.max(wpt)
	elif shape is ConcavePolygonShape3D:
		for pt in shape.get_faces():
			var wpt = xform * pt
			min_pt = min_pt.min(wpt)
			max_pt = max_pt.max(wpt)
	else:
		# Fallback approximation
		var org = xform.origin
		min_pt = org - Vector3(1, 1, 1)
		max_pt = org + Vector3(1, 1, 1)
		
	return {"min": min_pt, "max": max_pt}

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
