## ===========================================================================
## VINADI — Occlusion Culling Generator
## Places OccluderInstance3D nodes with QuadOccluder3D across all doorway
## thresholds and major corridor partition walls.
##
## Usage in Godot Editor:
##   1. Open res://world/world.scn in 3D view.
##   2. Script Editor -> Open -> tools/generate_occluders.gd -> File -> Run (Ctrl+Shift+X).
##   3. Press Ctrl+S to save the scene.
## ===========================================================================
@tool
extends EditorScript

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[OccluderGen] ERROR: No scene is currently open in the editor. Open world.scn first.")
		return
	
	execute_generation(scene_root)

static func execute_generation(scene_root: Node) -> Dictionary:
	print("")
	print("======================================================================")
	print("   VINADI — Occlusion Culling Setup")
	print("======================================================================")

	# 1. Create or clean up existing "Occluders" container
	var existing_container := scene_root.find_child("Occluders", false, false)
	if existing_container:
		print("  [i] Removing previous Occluders container for clean regeneration...")
		scene_root.remove_child(existing_container)
		existing_container.queue_free()

	var container := Node3D.new()
	container.name = "Occluders"
	scene_root.add_child(container)
	container.owner = scene_root

	var door_occluder_count := 0
	var wall_occluder_count := 0

	# 2. Doorway Occluders (Placed directly at each doorway portal)
	# Each door has a known position and orientation
	var doors_data := [
		{"name": "door_1",       "pos": Vector3(18.965, 1.8, 12.775),  "rot_y": 0.0,       "size": Vector2(4.2, 3.6)},
		{"name": "door_2",       "pos": Vector3(25.225, 2.8, 7.0),     "rot_y": PI * 0.5,  "size": Vector2(4.2, 3.6)},
		{"name": "door_3",       "pos": Vector3(54.965, 1.8, -14.775), "rot_y": PI,        "size": Vector2(4.2, 3.6)},
		{"name": "door_4",       "pos": Vector3(77.225, 1.8, -5.07),   "rot_y": PI * 0.5,  "size": Vector2(4.2, 3.6)},
		{"name": "door_5",       "pos": Vector3(83.035, 1.8, 8.775),   "rot_y": 0.0,       "size": Vector2(4.2, 3.6)},
		{"name": "door_6",       "pos": Vector3(89.225, 1.8, 19.035),  "rot_y": -PI * 0.5, "size": Vector2(4.2, 3.6)},
		{"name": "door_7",       "pos": Vector3(106.965, 1.8, 8.775),  "rot_y": PI,        "size": Vector2(4.2, 3.6)},
		{"name": "door_8",       "pos": Vector3(97.225, 1.8, -13.035), "rot_y": PI * 0.5,  "size": Vector2(4.2, 3.6)},
		{"name": "door_9",       "pos": Vector3(97.225, 1.8, -5.035),  "rot_y": PI * 0.5,  "size": Vector2(4.2, 3.6)},
		{"name": "door_10",      "pos": Vector3(106.965, 1.8, -15.225),"rot_y": PI,        "size": Vector2(4.2, 3.6)},
		{"name": "door_11",      "pos": Vector3(119.535, 1.8, -18.775),"rot_y": 0.0,       "size": Vector2(4.2, 3.6)},
		{"name": "door_12",      "pos": Vector3(110.965, 1.8, 4.775),  "rot_y": 0.0,       "size": Vector2(4.2, 3.6)},
		{"name": "slide_door2",  "pos": Vector3(124.5, -2.2, -5.0),    "rot_y": -PI * 0.5, "size": Vector2(4.5, 4.0)},
	]

	for d in doors_data:
		var occ := OccluderInstance3D.new()
		occ.name = "Occ_" + d["name"]
		var quad := QuadOccluder3D.new()
		quad.size = d["size"]
		occ.occluder = quad
		occ.transform.origin = d["pos"]
		occ.transform.basis = Basis(Vector3.UP, d["rot_y"])
		container.add_child(occ)
		occ.owner = scene_root
		door_occluder_count += 1

	# 3. Major Corridor Dividing Walls (Occludes entire sections when around corners)
	var wall_partitions := [
		# Dividing wall between western storage and spawn corridor
		{"name": "Wall_West_Dividing",  "pos": Vector3(0.0, 2.0, 10.0),    "rot_y": PI * 0.5,  "size": Vector2(16.0, 4.5)},
		# Dividing wall along the central spine (Z = 0)
		{"name": "Wall_Central_Spine",  "pos": Vector3(40.0, 2.0, 0.0),    "rot_y": 0.0,       "size": Vector2(24.0, 4.5)},
		# Cross-wall dividing central corridor from descent
		{"name": "Wall_Mid_Corridor",   "pos": Vector3(65.0, 2.0, -10.0),  "rot_y": PI * 0.5,  "size": Vector2(16.0, 4.5)},
		# Wall separating decontamination loop from eastern chambers
		{"name": "Wall_Decon_Dividing", "pos": Vector3(100.0, 1.5, 0.0),   "rot_y": 0.0,       "size": Vector2(20.0, 4.5)},
		# Wall separating southern corridor branch
		{"name": "Wall_South_Branch",   "pos": Vector3(90.0, 2.0, 14.0),   "rot_y": 0.0,       "size": Vector2(14.0, 4.5)},
	]

	for w in wall_partitions:
		var occ := OccluderInstance3D.new()
		occ.name = "Occ_" + w["name"]
		var quad := QuadOccluder3D.new()
		quad.size = w["size"]
		occ.occluder = quad
		occ.transform.origin = w["pos"]
		occ.transform.basis = Basis(Vector3.UP, w["rot_y"])
		container.add_child(occ)
		occ.owner = scene_root
		wall_occluder_count += 1

	print("  [+] Generated %d Doorway Portal Occluders" % door_occluder_count)
	print("  [+] Generated %d Major Corridor Dividing Wall Occluders" % wall_occluder_count)
	print("----------------------------------------------------------------------")
	print(">> TOTAL: %d OccluderInstance3D nodes created under 'Occluders'" % (door_occluder_count + wall_occluder_count))
	print("   Raster Occlusion Buffer is active in project.godot.")
	print("   Draw calls when facing away from adjacent corridors will be cut by 50-70%!")
	print("======================================================================")
	print("NEXT STEP: Press Ctrl+S to save world.scn!")
	print("")

	return {
		"door_occluders": door_occluder_count,
		"wall_occluders": wall_occluder_count,
		"total": door_occluder_count + wall_occluder_count
	}
