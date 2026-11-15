@tool
extends SceneTree

func _init():
	var file = FileAccess.open("res://stair_area_nodes.txt", FileAccess.WRITE)
	var world_scene = load("res://world/world.tscn")
	var root = world_scene.instantiate()
	
	# Let's inspect everything around stair_006/007 (X around 19, Y around -4 to 2, Z around 10 to 25)
	# and stair_008/009 (X around -11, Y around -4 to 2, Z around 0 to 10)
	
	file.store_line("=== ALL 3D NODES NEAR STAIR 006 / 007 ===")
	_scan_area(root, Transform3D.IDENTITY, Vector3(10, -8, 8), Vector3(25, 4, 25), file)
	
	file.store_line("\n=== ALL 3D NODES NEAR STAIR 008 / 009 ===")
	_scan_area(root, Transform3D.IDENTITY, Vector3(-16, -8, -2), Vector3(-2, 4, 12), file)
	
	file.close()
	root.free()
	quit()

func _scan_area(node: Node, parent_xform: Transform3D, area_min: Vector3, area_max: Vector3, file: FileAccess):
	var curr_xform = parent_xform
	if node is Node3D:
		curr_xform = parent_xform * node.transform
		var org = curr_xform.origin
		if _point_in_box(org, area_min, area_max):
			file.store_line("Node: " + _get_dummy_path(node) + " (" + node.get_class() + ")")
			file.store_line("  Origin: " + str(org))
			if node is MeshInstance3D and node.mesh:
				var aabb = node.mesh.get_aabb()
				var w_min = curr_xform * aabb.position
				var w_max = curr_xform * (aabb.position + aabb.size)
				file.store_line("  Mesh AABB: " + str(aabb) + " World approx: " + str(w_min) + " to " + str(w_max))
			if node is CollisionShape3D and node.shape:
				file.store_line("  Col Shape: " + node.shape.get_class())
				if node.shape is BoxShape3D:
					file.store_line("    Box size: " + str(node.shape.size))
				elif node.shape is ConvexPolygonShape3D:
					file.store_line("    Convex pts: " + str(node.shape.points.size()))
	for child in node.get_children():
		_scan_area(child, curr_xform, area_min, area_max, file)

func _point_in_box(p: Vector3, bmin: Vector3, bmax: Vector3) -> bool:
	return p.x >= bmin.x and p.x <= bmax.x and p.y >= bmin.y and p.y <= bmax.y and p.z >= bmin.z and p.z <= bmax.z

func _get_dummy_path(node: Node) -> String:
	var p = node.name
	var curr = node.get_parent()
	while curr:
		p = curr.name + "/" + p
		curr = curr.get_parent()
	return p
