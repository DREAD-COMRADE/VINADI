@tool
extends SceneTree

func _init():
	var file = FileAccess.open("res://walk_simulation.txt", FileAccess.WRITE)
	file.store_line("=== WALK SIMULATION ACROSS wall_4x4_224 ===")
	
	var world_scene = load("res://world/world.tscn")
	var root = world_scene.instantiate()
	
	# Collect all colliders with their exact shapes and transforms
	var all_colliders = []
	_collect_all_colliders(root, Transform3D.IDENTITY, all_colliders)
	
	var stand_capsule = CapsuleShape3D.new()
	stand_capsule.radius = 0.4
	stand_capsule.height = 1.8
	
	var crouch_capsule = CapsuleShape3D.new()
	crouch_capsule.radius = 0.4
	crouch_capsule.height = 1.0
	
	# Test both landing areas
	# Area A: stair_008 & 009: floor at Y = -3.0, X in [-13, -5], Z in [1.1, 5.1]
	# Area B: stair_006 & 007: floor at Y = -4.0, X in [15.1, 19.1], Z in [12.0, 20.0]
	
	var test_areas = [
		{"name": "Landing 008/009", "floor_y": -3.0, "x_range": [-12.5, -5.5], "z_range": [1.5, 4.5]},
		{"name": "Landing 006/007", "floor_y": -4.0, "x_range": [15.5, 18.5], "z_range": [12.5, 19.5]}
	]
	
	for area in test_areas:
		file.store_line("\n==================================================")
		file.store_line("TESTING: " + area.name + " (Floor Y = " + str(area.floor_y) + ")")
		
		# Sample a grid across this landing
		var step = 0.5
		var x = area.x_range[0]
		while x <= area.x_range[1]:
			var z = area.z_range[0]
			while z <= area.z_range[1]:
				# Player bottom is at floor_y
				# For standing: center_y = floor_y + 0.9
				var stand_center = Vector3(x, area.floor_y + 0.9, z)
				# For crouching: center_y = floor_y + 0.5
				var crouch_center = Vector3(x, area.floor_y + 0.5, z)
				
				var stand_hits = []
				var crouch_hits = []
				
				# Check collision against all colliders
				for col in all_colliders:
					# Ignore the floor itself (wall_4x4_224 collision shape)
					if "wall_4x4_224" in col.path:
						continue
					
					if _check_capsule_overlap(stand_capsule, stand_center, col):
						stand_hits.append(col)
					if _check_capsule_overlap(crouch_capsule, crouch_center, col):
						crouch_hits.append(col)
				
				# If blocked standing BUT NOT CROUCHING:
				if stand_hits.size() > 0 and crouch_hits.size() == 0:
					file.store_line(">>> BLOCKED STANDING BUT FREE CROUCHING at X=" + str(x) + ", Z=" + str(z) + "!")
					for h in stand_hits:
						file.store_line("    Blocked by: " + h.path)
						file.store_line("      Shape: " + h.shape.get_class() + " Bounds: " + str(h.bounds_min) + " to " + str(h.bounds_max))
				elif stand_hits.size() > 0 and crouch_hits.size() > 0:
					file.store_line("Blocked BOTH standing and crouching at X=" + str(x) + ", Z=" + str(z))
					for h in stand_hits:
						file.store_line("    Blocked by: " + h.path)
				
				z += step
			x += step
			
	file.close()
	root.free()
	quit()

func _check_capsule_overlap(capsule: CapsuleShape3D, center: Vector3, col: Dictionary) -> bool:
	# Approximate capsule as bounding box or cylinder/segments
	var cap_min = center - Vector3(capsule.radius, capsule.height * 0.5, capsule.radius)
	var cap_max = center + Vector3(capsule.radius, capsule.height * 0.5, capsule.radius)
	
	# Quick AABB test
	if not _aabb_overlaps(cap_min, cap_max, col.bounds_min, col.bounds_max):
		return false
		
	# Detailed shape test
	if col.shape is BoxShape3D:
		# Check box vs capsule AABB or oriented box
		# Let's do oriented box vs capsule segments
		return _box_intersects_capsule(col.shape, col.xform, center, capsule.height, capsule.radius)
	elif col.shape is ConvexPolygonShape3D:
		return _convex_intersects_capsule(col.shape, col.xform, center, capsule.height, capsule.radius)
	elif col.shape is ConcavePolygonShape3D:
		return true # AABB matched
	return true

func _box_intersects_capsule(box: BoxShape3D, box_xform: Transform3D, cap_center: Vector3, cap_h: float, cap_r: float) -> bool:
	# Transform capsule center into box local space
	var inv = box_xform.affine_inverse()
	var local_center = inv * cap_center
	var half_h = (cap_h * 0.5) - cap_r
	if half_h < 0.0: half_h = 0.0
	
	var p1 = inv * (cap_center + Vector3(0, half_h, 0))
	var p2 = inv * (cap_center - Vector3(0, half_h, 0))
	
	var box_half = box.size * 0.5
	# Check distance from segment (p1, p2) to AABB [-box_half, box_half]
	# Simple sample along segment
	for i in range(11):
		var t = i / 10.0
		var p = p1.lerp(p2, t)
		var closest = p.clamp(-box_half, box_half)
		if p.distance_to(closest) <= cap_r:
			return true
	return false

func _convex_intersects_capsule(convex: ConvexPolygonShape3D, xform: Transform3D, cap_center: Vector3, cap_h: float, cap_r: float) -> bool:
	# Check distance to convex or points
	# For simplicity, if convex bounds overlap capsule segment closely:
	var half_h = (cap_h * 0.5) - cap_r
	if half_h < 0.0: half_h = 0.0
	var p1 = cap_center + Vector3(0, half_h, 0)
	var p2 = cap_center - Vector3(0, half_h, 0)
	
	# If any convex vertex is within cap_r of segment, or segment center is inside convex
	for i in range(7):
		var t = i / 6.0
		var p = p1.lerp(p2, t)
		# check if p is inside all planes of convex
		var inside = true
		# We can approximate with points
		var min_dist = 999999.0
		for pt in convex.points:
			var wpt = xform * pt
			var d = wpt.distance_to(p)
			if d < min_dist:
				min_dist = d
		if min_dist <= cap_r:
			return true
			
	# Also check if convex vertices are inside capsule
	for pt in convex.points:
		var wpt = xform * pt
		var t = clamp((wpt.y - (cap_center.y - half_h)) / (2.0 * half_h if half_h > 0 else 1.0), 0.0, 1.0)
		var seg_pt = Vector3(cap_center.x, (cap_center.y - half_h) + t * 2.0 * half_h, cap_center.z)
		if wpt.distance_to(seg_pt) <= cap_r:
			return true
			
	return false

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
			"path": _get_dummy_path(node),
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
		var org = xform.origin
		min_pt = org - Vector3(1, 1, 1)
		max_pt = org + Vector3(1, 1, 1)
		
	return {"min": min_pt, "max": max_pt}
