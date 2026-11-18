## ===========================================================================
## VINADI — MultiMesh Optimization Tool
## Converts repeated MeshInstance3D nodes into MultiMeshInstance3D.
##
## Targets:
##   - cieling_prop (71 -> 1 draw call)
##   - cieling_prop_2 (16 -> 2 draw calls)
##   - light_2 (40 -> 1 draw call)
##   - wall_pipe (63 -> 3 draw calls, preserves all 59 collision shapes!)
##
## Usage in Godot Editor:
##   1. Open res://world/world.scn in 3D view.
##   2. Script Editor -> Open -> tools/convert_to_multimesh.gd -> File -> Run (Ctrl+Shift+X).
##   3. Press Ctrl+S to save the scene.
## ===========================================================================
@tool
extends EditorScript

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[MultiMesh] ERROR: No scene is currently open in the editor. Open world.scn first.")
		return
	
	execute_conversion(scene_root)

static func execute_conversion(scene_root: Node) -> Dictionary:
	print("")
	print("======================================================================")
	print("   VINADI — MultiMesh Batching Conversion")
	print("======================================================================")

	var targets := ["cieling_prop", "cieling_prop_2", "light_2", "wall_pipe"]
	var total_original := 0
	var total_multimesh := 0
	var collisions_saved := 0

	for target_name in targets:
		var parent := scene_root.find_child(target_name, true, false) as Node3D
		if not parent:
			print("[-] Target group '%s' not found. Skipping." % target_name)
			continue

		var result = _convert_group(parent, scene_root)
		total_original += result.original_count
		total_multimesh += result.multimesh_count
		collisions_saved += result.collisions_preserved
		print("  [+] %-15s: %3d meshes -> %2d MultiMesh (saved %3d calls, preserved %2d collisions)" % [
			target_name,
			result.original_count,
			result.multimesh_count,
			result.original_count - result.multimesh_count,
			result.collisions_preserved
		])

	print("----------------------------------------------------------------------")
	print(">> SUMMARY:")
	print("   Original draw calls:   %d" % total_original)
	print("   Batched MultiMeshes:   %d" % total_multimesh)
	print("   Net Draw Calls Saved:  %d calls eliminated!" % (total_original - total_multimesh))
	print("   Collisions Preserved:  %d" % collisions_saved)
	print("======================================================================")
	print("NEXT STEP: Press Ctrl+S to save world.scn!")
	print("")

	return {
		"original": total_original,
		"multimesh": total_multimesh,
		"saved": total_original - total_multimesh,
		"collisions": collisions_saved
	}

static func _convert_group(parent: Node3D, scene_root: Node) -> Dictionary:
	# 1. Collect all direct MeshInstance3D children
	var mesh_groups := {} # mesh_resource -> Array of {transform: Transform3D, mat_override: Material, collisions: Array}
	var children_to_remove: Array[Node] = []
	var total_collisions := 0

	# Container for preserved collision bodies
	var collision_container: Node3D = null

	for child in parent.get_children():
		if child is MeshInstance3D and child.mesh:
			var mi := child as MeshInstance3D
			var m: Mesh = mi.mesh
			if not mesh_groups.has(m):
				mesh_groups[m] = []

			# Extract any collision children
			var collisions: Array[Node] = []
			for sub_c in mi.get_children():
				if sub_c is CollisionObject3D or sub_c is StaticBody3D:
					collisions.append(sub_c)

			mesh_groups[m].append({
				"node": mi,
				"transform": mi.transform,
				"mat_override": mi.material_override,
				"collisions": collisions
			})
			children_to_remove.append(mi)

	if mesh_groups.is_empty():
		return {"original_count": 0, "multimesh_count": 0, "collisions_preserved": 0}

	var original_count := children_to_remove.size()
	var mm_count := 0

	# 2. For each unique mesh, create a MultiMeshInstance3D
	var mesh_index := 0
	for m in mesh_groups:
		mesh_index += 1
		var instances: Array = mesh_groups[m]
		var count := instances.size()

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = false
		mm.use_custom_data = false
		mm.mesh = m
		mm.instance_count = count

		var shared_mat: Material = null

		for i in range(count):
			var data: Dictionary = instances[i]
			mm.set_instance_transform(i, data.transform)
			if shared_mat == null and data.mat_override != null:
				shared_mat = data.mat_override

			# Preserve collisions by reparenting to parent
			if not data.collisions.is_empty():
				if collision_container == null:
					collision_container = Node3D.new()
					collision_container.name = "Collisions"
					parent.add_child(collision_container)
					collision_container.owner = scene_root

				for col in data.collisions:
					var mi_node: Node3D = data.node
					# Calculate transform of collision relative to parent
					var col_xform: Transform3D = mi_node.transform * col.transform
					col.owner = null
					mi_node.remove_child(col)
					collision_container.add_child(col)
					col.transform = col_xform
					col.owner = scene_root
					_set_owner_recursive(col, scene_root)
					total_collisions += 1

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MultiMesh_%s_%d" % [m.resource_name if m.resource_name != "" else "Mesh", mesh_index]
		mmi.multimesh = mm
		mmi.material_override = shared_mat
		mmi.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC # Samples LightmapGI Probes!
		parent.add_child(mmi)
		mmi.owner = scene_root
		mm_count += 1

	# 3. Clean up the original discrete MeshInstance3D nodes
	for mi in children_to_remove:
		parent.remove_child(mi)
		mi.queue_free()

	return {
		"original_count": original_count,
		"multimesh_count": mm_count,
		"collisions_preserved": total_collisions
	}

static func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	for c in node.get_children():
		c.owner = new_owner
		_set_owner_recursive(c, new_owner)
