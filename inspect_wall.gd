@tool
extends SceneTree

func _init():
	var file = FileAccess.open("res://inspect_log.txt", FileAccess.WRITE)
	file.store_line("=== INSPECT START ===")
	
	var world_scene = load("res://world/world.tscn")
	if not world_scene:
		file.store_line("Failed to load world scene")
		file.close()
		quit()
		return
	var root = world_scene.instantiate()
	
	file.store_line("--- Searching for wall_4x4_224 nodes ---")
	var nodes = []
	_find_nodes_by_name(root, "wall_4x4_224", nodes)
	
	file.store_line("Found count: " + str(nodes.size()))
	for n in nodes:
		file.store_line("\nFound node: " + str(n.get_path()))
		file.store_line("MeshInstance3D transform: " + str(n.transform))
		if n.mesh:
			file.store_line("Mesh AABB: " + str(n.mesh.get_aabb()))
		
		# Look at children
		for child in n.get_children():
			file.store_line("  Child: " + child.name + " (" + child.get_class() + ")")
			file.store_line("    Child transform: " + str(child.transform))
			if child is CollisionShape3D:
				file.store_line("    Shape: " + str(child.shape))
				if child.shape is BoxShape3D:
					file.store_line("    BoxShape3D size: " + str(child.shape.size))
			for grandchild in child.get_children():
				file.store_line("    Grandchild: " + grandchild.name + " (" + grandchild.get_class() + ")")
				file.store_line("      Transform: " + str(grandchild.transform))
				if grandchild is CollisionShape3D:
					file.store_line("      Shape: " + str(grandchild.shape))
					if grandchild.shape is BoxShape3D:
						file.store_line("      BoxShape3D size: " + str(grandchild.shape.size))
					elif grandchild.shape is ConvexPolygonShape3D:
						file.store_line("      Convex points count: " + str(grandchild.shape.points.size()))
					elif grandchild.shape is ConcavePolygonShape3D:
						file.store_line("      Concave faces count: " + str(grandchild.shape.get_faces().size()))
		
		# Also check parent
		var parent = n.get_parent()
		file.store_line("  Parent: " + parent.name + " (" + parent.get_class() + ")")
		file.store_line("    Parent transform: " + str(parent.transform))
		for pchild in parent.get_children():
			if pchild != n:
				file.store_line("    Sibling: " + pchild.name + " (" + pchild.get_class() + ")")
				if pchild is StaticBody3D:
					for c in pchild.get_children():
						if c is CollisionShape3D:
							file.store_line("      Sibling collision shape: " + str(c.shape))
							if c.shape is BoxShape3D:
								file.store_line("        Box size: " + str(c.shape.size))
							elif c.shape is ConvexPolygonShape3D:
								file.store_line("        Convex points: " + str(c.shape.points))
	
	file.store_line("=== INSPECT DONE ===")
	file.close()
	root.free()
	quit()

func _find_nodes_by_name(node: Node, target_name: String, result: Array):
	if target_name in node.name:
		result.append(node)
	for child in node.get_children():
		_find_nodes_by_name(child, target_name, result)
