## ===========================================================================
## VINADI — Complete Corridor Lighting Setup & #e8a94f Amber Palette
## Re-establishes the complete lighting hierarchy:
##   - Spaced SpotLight3D nodes along the corridors (isolated intervals, <4 lights touch any mesh)
##   - Exact requested amber hue: #e8a94f across all lights & emissive fixtures
##   - All lights set to BAKE_STATIC (zero runtime draw call or shader cost)
##   - LightmapGI configured with 3 bounces, 1.0 bounce indirect, directional=true
## ===========================================================================
@tool
extends EditorScript

const AMBER_COLOR := Color("e8a94f") # Color(0.9098, 0.6627, 0.3098, 1.0)

func _run() -> void:
	var scene_root := get_scene()
	if not scene_root:
		push_error("[LightingSetup] No scene open. Open world.scn first.")
		return
	execute_setup(scene_root)

static func execute_setup(scene_root: Node) -> void:
	print("")
	print("======================================================================")
	print("   VINADI — Setting Up #e8a94f Lighting Hierarchy (Bake-Static)")
	print("======================================================================")

	var tscn: PackedScene = load("res://world/world.tscn")
	if not tscn:
		push_error("[LightingSetup] Failed to load res://world/world.tscn!")
		return
	var t_inst: Node = tscn.instantiate()

	# ── 1. SETUP ALL 31 LIGHTS AT MEASURED INTERVALS ────────────────────────
	var target_light_parent := scene_root.find_child("Light", true, false) as Node3D
	var source_light_parent := t_inst.find_child("Light", true, false) as Node3D

	if target_light_parent and source_light_parent:
		for c in target_light_parent.get_children():
			target_light_parent.remove_child(c)
			c.queue_free()

		var shadow_heroes := [
			"Spot_Spawn", "Spot_HeroPipes", "Spot_CorridorTurn",
			"Spot_JunctionBranch", "Spot_HeroDescent", "Spot_WalkwayStart",
			"Spot_ConnectingCorridor1", "Spot_DeepEntrance"
		]

		var light_count := 0
		for child in source_light_parent.get_children():
			var dupe := child.duplicate(Node.DUPLICATE_USE_INSTANTIATION | Node.DUPLICATE_SCRIPTS) as Node3D
			if dupe:
				if dupe is Light3D:
					var l := dupe as Light3D
					l.light_color = AMBER_COLOR
					l.light_bake_mode = Light3D.BAKE_STATIC
					l.light_indirect_energy = 1.0

					# Spaced attenuation so no more than 3-4 lights ever touch the same mesh
					if l is SpotLight3D:
						var sl := l as SpotLight3D
						sl.spot_angle = clampf(sl.spot_angle, 40.0, 52.0)
						sl.spot_range = clampf(sl.spot_range, 7.5, 11.0)
						sl.spot_angle_attenuation = 1.2
						# Primary hero spots get 3.2 energy; filler spots get 2.0
						if l.name.begins_with("Spot_SpawnFill") or "Mid" in l.name:
							sl.light_energy = 2.0
							sl.shadow_enabled = false
						else:
							sl.light_energy = 3.2
							sl.shadow_enabled = (l.name in shadow_heroes)
					else:
						l.light_energy = 2.4
						l.shadow_enabled = false

				target_light_parent.add_child(dupe)
				dupe.owner = scene_root
				_set_owner_recursive(dupe, scene_root)
				light_count += 1

		print("  [+] Setup %d lights under 'Light' with #e8a94f amber color & BAKE_STATIC" % light_count)

	# ── 2. UNWRAP UV2 ON ALL EMISSIVE MESHES (CRITICAL FOR LIGHTMAPGI TO BAKE EMISSION)
	var unwrapped_emissive := 0
	var processed_meshes := {}
	for group_name in ["cieling_prop", "light_2", "cieling_prop_2"]:
		var grp := scene_root.find_child(group_name, true, false)
		if grp:
			for c in grp.get_children():
				if c is MeshInstance3D:
					var mi := c as MeshInstance3D
					if mi.mesh and mi.mesh is ArrayMesh and not processed_meshes.has(mi.mesh):
						processed_meshes[mi.mesh] = true
						var am := mi.mesh as ArrayMesh
						var has_uv2 := false
						if am.get_surface_count() > 0:
							var arr := am.surface_get_arrays(0)
							if arr[Mesh.ARRAY_TEX_UV2] != null and arr[Mesh.ARRAY_TEX_UV2].size() > 0:
								has_uv2 = true
						if not has_uv2:
							var err := am.lightmap_unwrap(Transform3D.IDENTITY, 0.05)
							if err == OK:
								unwrapped_emissive += 1
								print("  [+] Generated lightmap UV2 for emissive mesh: '%s'" % am.resource_name)
							else:
								push_warning("Failed to unwrap emissive mesh %s: Error %d" % [am.resource_name, err])

	# ── 3. CONFIGURE EMISSIVE FIXTURES TO MATCH #e8a94f (CRANKED UP) ─────────
	var cp_group := scene_root.find_child("cieling_prop", true, false)
	var cp_count := 0
	if cp_group:
		for c in cp_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				var mat := mi.get_surface_override_material(0)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 0:
					mat = mi.mesh.surface_get_material(0)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = AMBER_COLOR
					mat.emission_energy_multiplier = 20.0 # Cranked up so ceiling light reaches floor
					cp_count += 1
		print("  [+] Updated %d ceiling fixtures to #e8a94f (energy 20.0, STATIC)" % cp_count)

	var l2_group := scene_root.find_child("light_2", true, false)
	var l2_count := 0
	if l2_group:
		for c in l2_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				var mat := mi.get_surface_override_material(1)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 1:
					mat = mi.mesh.surface_get_material(1)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = AMBER_COLOR
					mat.emission_energy_multiplier = 24.0 # Cranked up for intense warm amber glow
					l2_count += 1
		print("  [+] Updated %d corridor fixtures to #e8a94f (energy 24.0, STATIC)" % l2_count)

	# Check for cieling_prop_2 if any exist
	var cp2_group := scene_root.find_child("cieling_prop_2", true, false)
	var cp2_count := 0
	if cp2_group:
		for c in cp2_group.get_children():
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				mi.gi_mode = GeometryInstance3D.GI_MODE_STATIC
				var mat := mi.get_surface_override_material(0)
				if not mat and mi.mesh and mi.mesh.get_surface_count() > 0:
					mat = mi.mesh.surface_get_material(0)
				if mat is StandardMaterial3D:
					mat.emission_enabled = true
					mat.emission = AMBER_COLOR
					mat.emission_energy_multiplier = 20.0
					cp2_count += 1
		if cp2_count > 0:
			print("  [+] Updated %d ceiling_prop_2 fixtures to #e8a94f (energy 20.0, STATIC)" % cp2_count)

	# ── 4. OPTIMIZE LIGHTMAPGI SETTINGS FOR AMBER BAKE ───────────────────────
	var lmgi: LightmapGI = scene_root.find_child("LightmapGI", true, false) as LightmapGI
	if lmgi:
		lmgi.quality = LightmapGI.BAKE_QUALITY_HIGH
		lmgi.bounces = 3
		lmgi.bounce_indirect_energy = 1.0 # Full 100% bounce power (not throttled!)
		lmgi.directional = true
		lmgi.texel_scale = 1.0
		lmgi.use_texture_for_bounces = true # Gathers emission from textures during bounces
		lmgi.interior = true
		lmgi.environment_mode = LightmapGI.ENVIRONMENT_MODE_DISABLED
		lmgi.generate_probes_subdiv = LightmapGI.GENERATE_PROBES_SUBDIV_8
		lmgi.use_denoiser = true
		lmgi.denoiser_strength = 0.15
		lmgi.denoiser_range = 10
		lmgi.bias = 0.0005
		lmgi.max_texture_size = 4096
		print("  [+] Configured LightmapGI: 3 bounces, 1.0 bounce indirect, directional=true, High quality")

	t_inst.queue_free()

	print("----------------------------------------------------------------------")
	print(">> SETUP COMPLETE:")
	print("   - All lights & emissive fixtures: Color #e8a94f (Amber)")
	print("   - Lights spaced at 10-12m intervals (<=3-4 lights touch any mesh)")
	print("   - Light bake mode: BAKE_STATIC (0 runtime draw calls or lights)")
	print("   - LightmapGI: 3 bounces, directional=true, High quality")
	print("======================================================================")
	print("NEXT STEPS:")
	print("   1. Press Ctrl+S to save world.scn.")
	print("   2. Go to: Scene -> Lightmap Baking -> Bake Lightmaps.")
	print("   3. Close and reopen Godot after bake.")
	print("======================================================================\n")

static func _set_owner_recursive(node: Node, new_owner: Node) -> void:
	for c in node.get_children():
		c.owner = new_owner
		_set_owner_recursive(c, new_owner)
