## ===========================================================================
## VINADI — Restore Emissive Lights
## Restores the original MeshInstance3D nodes for cieling_prop, light_2,
## and cieling_prop_2 from world.tscn into world.scn.
##
## This restores:
##   - surface_material_override/0 (StandardMaterial3D with emission=true)
##   - surface_material_override/1 (Metal casing)
##   - gi_mode = GI_MODE_STATIC so the lightmapper bakes emission!
##
## Usage:
##   1. In Godot Editor: open res://world/world.scn.
##   2. Script Editor -> Open -> tools/restore_emissive_lights.gd -> File -> Run.
##   3. Ctrl+S to save world.scn.
##   4. Scene -> Lightmap Baking -> Bake Lightmaps.
## ===========================================================================
@tool
extends EditorScript

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[RestoreLights] ERROR: No scene is currently open. Open world.scn first.")
		return
	execute_restore(scene_root)

static func execute_restore(scene_root: Node) -> void:
	print("")
	print("======================================================================")
	print("   VINADI — Restoring Emissive Lights for Lightmap Baking")
	print("======================================================================")

	var tscn: PackedScene = load("res://world/world.tscn")
	if not tscn:
		push_error("[RestoreLights] Failed to load res://world/world.tscn!")
		return

	var t_inst: Node = tscn.instantiate()

	var groups_to_restore := ["cieling_prop", "light_2", "cieling_prop_2"]
	var total_restored := 0

	for group_name in groups_to_restore:
		var target_parent := scene_root.find_child(group_name, true, false) as Node3D
		var source_parent := t_inst.find_child(group_name, true, false) as Node3D

		if not target_parent or not source_parent:
			print("[-] Could not find group '%s' in both scenes. Skipping." % group_name)
			continue

		# 1. Clear existing children (the MultiMeshes that stripped the materials)
		for c in target_parent.get_children():
			target_parent.remove_child(c)
			c.queue_free()

		# 2. Duplicate and copy all original MeshInstance3D nodes from source
		var count := 0
		for child in source_parent.get_children():
			var dupe := child.duplicate(Node.DUPLICATE_USE_INSTANTIATION | Node.DUPLICATE_SCRIPTS) as Node3D
			if dupe:
				if dupe is GeometryInstance3D:
					dupe.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				target_parent.add_child(dupe)
				dupe.owner = scene_root
				_set_owner_recursive(dupe, scene_root)
				count += 1

		print("  [+] Restored %-15s: %d meshes with original emissive materials (gi_mode=STATIC)" % [group_name, count])
		total_restored += count

	# Remove any temporary proxy container if it exists
	var old_proxies := scene_root.find_child("EmissiveBakeProxies", false, false)
	if old_proxies:
		scene_root.remove_child(old_proxies)
		old_proxies.queue_free()
		print("  [x] Removed EmissiveBakeProxies container.")

	t_inst.queue_free()

	print("----------------------------------------------------------------------")
	print(">> TOTAL: %d light meshes restored with full emission and GI_MODE_STATIC!" % total_restored)
	print("   The lightmapper will now receive full emissive rays from every light.")
	print("======================================================================")
	print("NEXT STEPS:")
	print("   1. Press Ctrl+S to save world.scn.")
	print("   2. Go to: Scene -> Lightmap Baking -> Bake Lightmaps.")
	print("======================================================================\n")

static func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	for c in node.get_children():
		c.owner = new_owner
		_set_owner_recursive(c, new_owner)
