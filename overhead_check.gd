@tool
extends SceneTree

func _init():
	var file = FileAccess.open("res://overhead_check.txt", FileAccess.WRITE)
	var world_scene = load("res://world/world.tscn")
	var root = world_scene.instantiate()
	
	# For stair_008 / stair_009 landing: X in [-13, -5], Z in [1, 5], floor at Y = -3.0
	# What meshes and colliders exist directly above this (Y between -3.0 and +5.0)?
	file.store_line("=== OBJECTS ABOVE stair_008/009 landing (Y from -3.0 to +4.0) ===")
	_find_objects_in_cylinder(root, Transform3D.IDENTITY, Vector3(-11, -3, 3), 4.0, -3.0, 4.0, file)
	
	file.store_line("\n=== OBJECTS ABOVE stair_006/007 landing (Y from -4.0 to +4.0) ===")
	_find_objects_in_cylinder(root, Transform3D.IDENTITY, Vector3(17, -4, 16), 4.0, -4.0, 4.0, file)
	
	file.close()
	root.free()
	quit()

func _find_objects_in_cylinder(node: Node, parent_xform: Transform3D, center: Vector3, radius: float, min_y: float, max_y: float, file: FileAccess):
	var curr_xform = parent_xform
	if node is Node3D:
		curr_xform = parent_xform * node.transform
		var org = curr_xform.origin
		var h_dist = Vector2(org.x - center.x, org.z - center.z).length()
		if h_dist <= radius and org.y >= min_y and org.y <= max_y:
			file.store_line("Node: " + _get_dummy_path(node) + " (" + node.get_class() + ") at " + str(org))
	for child in node.get_children():
		_find_objects_in_cylinder(child, curr_xform, center, radius, min_y, max_y, file)

func _get_dummy_path(node: Node) -> String:
	var p = node.name
	var curr = node.get_parent()
	while curr:
		p = curr.name + "/" + p
		curr = curr.get_parent()
	return p
