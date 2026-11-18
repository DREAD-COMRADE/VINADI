## ===========================================================================
## VINADI — Master Optimization Runner (Compatibility Renderer)
## Executes Priority 2 (Occlusion Culling), Priority 3 (MultiMesh Conversion),
## Priority 7 (LOD Visibility Ranges), and LightmapGI Configuration in one step.
##
## Usage in Godot Editor:
##   1. Open res://world/world.scn in the 3D editor.
##   2. Script Editor -> Open -> tools/apply_all_optimizations.gd -> File -> Run (Ctrl+Shift+X).
##   3. Press Ctrl+S to save the scene.
## ===========================================================================
@tool
extends EditorScript

const MultiMeshConverter = preload("res://tools/convert_to_multimesh.gd")
const OccluderGen = preload("res://tools/generate_occluders.gd")

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[MasterOpt] ERROR: No scene is currently open in the editor. Open world.scn first.")
		return
	
	execute_all(scene_root)

static func execute_all(scene_root: Node) -> void:
	print("")
	print("======================================================================")
	print("   VINADI — Applying All Performance Optimizations")
	print("======================================================================")

	# 1. MultiMesh Conversion (Priority 3)
	print("\n>> STEP 1: MultiMesh Batching Conversion...")
	var mm_result = MultiMeshConverter.execute_conversion(scene_root)

	# 2. Occlusion Culling (Priority 2)
	print("\n>> STEP 2: Occlusion Culling Generation...")
	var occ_result = OccluderGen.execute_generation(scene_root)

	# 3. Small Prop Visibility Range LOD (Priority 7)
	print("\n>> STEP 3: Setting Visibility Ranges on Small Props...")
	var lod_count := _apply_prop_lod(scene_root)
	print("  [+] Applied 25m distance culling fade to %d small prop meshes." % lod_count)

	# 4. LightmapGI Best-Practice Configuration
	print("\n>> STEP 4: Configuring LightmapGI for High-Density / Clean Bake...")
	_configure_lightmap(scene_root)

	print("")
	print("======================================================================")
	print("   ALL OPTIMIZATIONS APPLIED SUCCESSFULLY!")
	print("======================================================================")
	print("   1. Draw calls reduced by %d from MultiMesh batching" % mm_result.saved)
	print("   2. %d Occluders placed to cull unseen corridor geometry" % occ_result.total)
	print("   3. %d small props culled at distance (>25m)" % lod_count)
	print("   4. LightmapGI configured: Directional OFF, Ultra Quality, 2.0 Texel Scale")
	print("----------------------------------------------------------------------")
	print("NEXT STEPS:")
	print("   1. Press Ctrl+S to save world.scn.")
	print("   2. Go to: Scene -> Lightmap Baking -> Bake Lightmaps.")
	print("   3. Close and reopen Godot to refresh the GLES3 texture cache.")
	print("======================================================================\n")

static func _apply_prop_lod(scene_root: Node) -> int:
	var prop_names := [
		"crate_lp_001", "crate_lp_002", "crate_lp_003", "crate_lp_004",
		"table_LP", "table_LP2", "table_LP3",
		"Box_v1_LP_001", "Box_v1_LP_002", "Box_v1_LP_003", "Box_v1_LP_004", "Box_v1_LP_005",
		"left_box_mesh_003", "left_box_mesh_004",
		"Cube_016", "Cube_017", "Cube_018"
	]
	var count := 0
	for p_name in prop_names:
		var node := scene_root.find_child(p_name, true, false)
		if node is GeometryInstance3D:
			var gi := node as GeometryInstance3D
			gi.visibility_range_end = 25.0
			gi.visibility_range_end_margin = 3.0
			gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			count += 1
	
	# Also apply to facility_props and console5 children if any
	for group_name in ["facility_props", "console5", "pipe_valve"]:
		var group := scene_root.find_child(group_name, true, false)
		if group:
			for c in group.get_children():
				if c is GeometryInstance3D:
					var gi := c as GeometryInstance3D
					gi.visibility_range_end = 28.0
					gi.visibility_range_end_margin = 3.0
					gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
					count += 1
	return count

static func _configure_lightmap(scene_root: Node) -> void:
	var lmgi: LightmapGI = scene_root.find_child("LightmapGI", true, false) as LightmapGI
	if not lmgi:
		lmgi = LightmapGI.new()
		lmgi.name = "LightmapGI"
		scene_root.add_child(lmgi)
		lmgi.owner = scene_root
		print("  [+] Created LightmapGI node")
	else:
		print("  [i] Found existing LightmapGI node")

	lmgi.quality = LightmapGI.BAKE_QUALITY_ULTRA
	lmgi.texel_scale = 2.0
	lmgi.bounces = 2
	lmgi.bounce_indirect_energy = 0.35
	lmgi.directional = false # Crucial for GLES3 / Web stability
	lmgi.use_texture_for_bounces = true
	lmgi.supersampling = true
	lmgi.supersampling_factor = 2.0
	lmgi.interior = true
	lmgi.environment_mode = LightmapGI.ENVIRONMENT_MODE_DISABLED
	lmgi.generate_probes_subdiv = LightmapGI.GENERATE_PROBES_SUBDIV_8
	lmgi.use_denoiser = true
	lmgi.denoiser_strength = 0.3
	lmgi.denoiser_range = 10
	lmgi.bias = 0.0005
	lmgi.max_texture_size = 4096
	print("  [+] LightmapGI properties configured successfully.")
